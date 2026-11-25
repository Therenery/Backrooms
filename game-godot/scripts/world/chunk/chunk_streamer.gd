extends Node3D
## 分块流式管理。
##
## 玩家为中心保留 5×5 活动窗口；每帧最多建一块，构建耗时记入 build_times。
## 离开窗口的块立即卸载，块容器进入对象池复用。碰撞体只随活动块存在。
##
## 这里只负责"把 ChunkData 变成节点"。地形内容由 chunk_gen 决定，
## 因此这一层可以同时服务室内与室外生成器。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")
const Detail := preload("res://scripts/world/chunk/chunk_detail.gd")
const Fitout := preload("res://scripts/world/chunk/chunk_fitout.gd")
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
## 旅馆门更高：4.8 米层高下 2.18 米的门像衣柜门。由 _populate 按层改写。
const WALL_T := 0.30
## L9 郊区车库宽；与 chunk_suburbs.gd 的 GARAGE_W 保持一致。
const GARAGE_W := 3.0
## 分块补给的确定性 uid：第 44 位是分块标记，随后 16+16+12 位依次是
## 块 x、块 z 与数组下标。动态掉落的 uid 从 1 递增，不会撞上这个区间。
const CHUNK_UID_BASE := 1 << 44
const CHUNK_UID_IDX_MASK := 0xFFF
## 地面散落物的 uid 区间。和补给分开一个标记位，两边下标从 0 各数各的，
## 不会撞号；捡过的散落物和捡过的补给一起写进 chunk_loot_taken。
const CLUTTER_UID_BASE := 1 << 45
## 1=+X 2=-X 16=+Z 32=-Z。墙的顶面被吊顶盖住、底面被地板盖住，
## 六面全建等于白扔三分之一的顶点。
const SIDE_FACES := 1 | 2 | 16 | 32

var level: Node3D
var def: Dictionary
var seed := 0

var active := {}
var pool: Array = []
var build_times: Array = []
## 最近 256 次逐帧建块记录，供性能探针定位慢块。只在探针里读。
var build_log: Array = []
var debug_builds := false
var last_data_ms := 0.0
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
## 墙裙（L5 旅馆专用）：踢脚线到腰线之间那块木饰面。
## 单独一个 builder 是因为它和踢脚/腰线不是同一种材质。
var _bsc: Geom.Builder = null
var _wainscot := false
## 墙面装饰：画布与壁灯灯罩。只有 L5 会用到。
var _cvb: Geom.Builder = null
var _mvb: Geom.Builder = null
var _door_h := DOOR_H
var _rail_y := 1.03
var _glow: Geom.Builder = null
## 黄铜小件：门把手、门牌、五金。只有 L5 有 brass 材质，别的层留空。
var _brb: Geom.Builder = null
## 水面 PlaneMesh 按块宽缓存；L10 每块 41.6 m，整层只建一次。
var _water_plane_cache := {}
var _spawn := Vector3.ZERO
## 出生朝向。生成器（旅馆）决定：玩家背对大楼梯、面朝大堂。
var _spawn_yaw := 0.0
var _tear_nests := {}
var _frame := 0
var _points_dirty := false
var _computer_proto: Node3D = null
var _pts_wait := 0

## 室外专用的常驻节点：远山剪影与风雪，只在对应 kit 下创建。
var _far_ridge: MeshInstance3D = null
var _weather: CPUParticles3D = null
## L404 的无限暗色底板，用来兜住 5×5 窗口之外的地平线。
var _ground_skirt: MeshInstance3D = null
var _skirt_y := -1.6
## L9 的低空雾团，跟着玩家平移。
var _mist: CPUParticles3D = null
## 室内空气灰尘。只在标了 dust 的层生成；跟着玩家走，不参与分块卸载。
var _dust: GPUParticles3D = null
## L10 的作物网格与雨。作物是每块一个 MultiMesh，网格只建一次。
var _crop_mesh: ArrayMesh = null
var _field_rain_t := 0.0
## 已经生成过切出点的块，避免卸载重载后同一个洞里反复冒切出点。
var _out_tear_chunks := {}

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
	# 室外地形有高度：出生点必须落在 (0,0) 块中心格的实际地面上。
	# 这里只多建一次数据（约 0.3~1 ms），换来玩家不会卡在岩石里或悬在半空。
	var kit := str(def.get("outdoor_kit", ""))
	if kit != "":
		var d0 = Gen.build(def, seed, 0, 0)
		if kit == "ocean":
			# 入口平台顶面在 water_y + 0.83；玩家原点在脚底，留 7 cm 余量。
			_spawn.y = float(d0.water_y) + 0.90
		elif d0.has_terrain():
			var idx: int = 10 * Data.TERRAIN_N + 10
			if idx >= 0 and idx < d0.terrain.size():
				_spawn.y = float(d0.terrain[idx]) + 0.30
		if bool(d0.water_on) and level != null:
			level.set_meta("water_y", float(d0.water_y))
	_center = Vector2i(0, 0)
	# 进层时先把出生点周围 3×3 同步建好，保证玩家脚下立刻有地板。
	# 外圈 16 块随后按帧预算补；这是唯一允许同步建多块的地方。
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			_build_chunk(Vector2i(dx, dz))
	_queue_window(_center)
	_refresh_points()
	_refresh_light_visibility()
	_make_outdoor_extras(kit)
	# 扬尘先关掉：现在是悬浮粒子，不像真的浮灰。要的是"会落到地上"的灰，
	# 不是贴在空气里的光点。等重做成有重力的灰再打开。
	# if kit == "" and bool(def.get("dust", false)):
	#	_make_dust()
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
	# 掉落物的 Label3D 会第一次解析三套字体（中英、符号、emoji），
	# 单次 60~200ms。不预热的话，前几个带补给的块会被顶到 200ms，
	# 性能探针直接判超 25ms。这里造一个中英混排标签把字体缓存打热。
	var warm_label := PropsScript.make_label3d("Aa 中文 0 ×2", 20, Color.WHITE)
	if warm_label != null:
		tmp.add_child(warm_label)
	# 补给第一次实例化要解析预制场景、物品模型和 Label3D 字体，
	# 单次实测 200~250ms（L0 的第一份补给落在 512m 外的块里，直接把那一帧顶到 240ms）。
	# 补给是随机撒的，首次出现可能在任何一块，这里把本层全部补给各造一件打热。
	var loot_ids: Array = []
	for _lk in def.get("loot", {}).keys():
		loot_ids.append(str(_lk))
	for _lk in def.get("initial_loot", {}).keys():
		if not loot_ids.has(str(_lk)):
			loot_ids.append(str(_lk))
	for k in loot_ids:
		if str(k) == "":
			continue
		PickupsScript.spawn(tmp, str(k), 1, Vector3.ZERO, {}, -1)
	# 室外层的实体模型/程序化外观第一次 setup 可能要 5~10 ms。
	# 接入分块后实体按块生成，第一次出现会落在某次建块里，把 p99 顶出去。
	# 进场时把本层可能出现的实体各实例化一次，把这份开销挪到读层阶段。
	var kit := str(def.get("outdoor_kit", ""))
	if kit != "":
		var seen_kinds := {}
		var kinds: Array = []
		for ed in def.get("entities", []):
			kinds.append(str(ed.get("kind", "")))
		if kit == "mountain":
			kinds.append("dog")
		for k in kinds:
			var ks := str(k)
			if ks == "" or seen_kinds.has(ks):
				continue
			if EntityScene.get_def(ks).is_empty():
				continue
			seen_kinds[ks] = true
			var pre = EntityScene.new()
			pre.setup(ks, def)
			tmp.add_child(pre)
			n += 1
	tmp.queue_free()
	print("[chunk] warmup %d models in %.0fms" % [n, float(Time.get_ticks_usec() - t0) / 1000.0])

func spawn_point() -> Vector3:
	return _spawn

func spawn_yaw() -> float:
	return _spawn_yaw

func active_count() -> int:
	return active.size()

## 主动块内的地表高度（世界坐标）。截图工具用它把相机压到地面之上，
## 避免山坡把镜头吞进岩体。找不到活动块时返回 -1e9。
func ground_height(wx: float, wz: float) -> float:
	var c := Grid.world_to_chunk(Vector3(wx, 0.0, wz), def)
	if not active.has(c):
		return -1.0e9
	var info: Dictionary = active[c]
	var data = info.get("data")
	if data == null or not data.has_terrain():
		return -1.0e9
	var s := float(data.size)
	var lx := wx - float(c.x) * s
	var lz := wz - float(c.y) * s
	return _terrain_h(data, lx, lz)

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
	# 远山剪影与风雪跟着玩家平移；它们没有碰撞，也不参与分块卸载。
	if _far_ridge != null:
		# 远山跟着玩家走，也在纵向上跟随。玩家爬到 200 米时，
		# 固定在地面高度的剪影会掉到视线以下，地平线就断了。
		_far_ridge.global_position = Vector3(p.global_position.x, p.global_position.y - 60.0, p.global_position.z)
	if _weather != null:
		_weather.global_position = Vector3(p.global_position.x, p.global_position.y + 14.0, p.global_position.z)
		# L10 的雨是「偶发短时」：每 168 秒里下 30 秒，其余时间关掉发射。
		if str(def.get("outdoor_kit", "")) == "field":
			_field_rain_t += _delta
			var raining := fmod(_field_rain_t, 168.0) < 30.0
			if _weather.emitting != raining:
				_weather.emitting = raining
	if _ground_skirt != null:
		_ground_skirt.global_position = Vector3(p.global_position.x, _skirt_y, p.global_position.z)
	if _mist != null:
		_mist.global_position = Vector3(p.global_position.x, p.global_position.y + 1.2, p.global_position.z)
	if _dust != null:
		# 灰尘盒跟着玩家走。local_coords=false，粒子在世界空间里飘，
		# 玩家转身时不会看到整盒灰尘跟着镜头平移。
		_dust.global_position = Vector3(p.global_position.x, p.global_position.y + 1.4, p.global_position.z)

	if not _pending.is_empty():
		var next: Vector2i = _pending.pop_front()
		if not active.has(next):
			var t0 := Time.get_ticks_usec()
			_build_chunk(next)
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			build_times.append(ms)
			if debug_builds:
				if ms > 25.0:
					print("[slow] chunk=%s ms=%.1f data=%.1f" % [str(next), ms, last_data_ms])
				build_log.append({"c": next, "ms": ms, "data": last_data_ms})
				if build_log.size() > 256:
					build_log.pop_front()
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
	# 室外块带地形网格、碰撞与构件，一次 free 三块会让紧随其后的建块
	# 被分配器拖慢到 8~10 ms。室外改成每帧只卸一块，窗口推进速度足够。
	if str(def.get("outdoor_kit", "")) != "":
		budget = 1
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
	var data_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	last_data_ms = data_ms
	prof["data"] = float(prof.get("data", 0.0)) + data_ms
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
	# 出生块的生成器可以指定落点与朝向（旅馆把玩家放在大楼梯脚下）。
	if c == Vector2i(0, 0) and not data.has_terrain():
		var sc: Vector2i = data.spawn_cell
		_spawn = Grid.cell_center(sc, def) + Vector3(0.0, 0.2, 0.0)
		_spawn_yaw = float(data.spawn_yaw)
	_points_dirty = true
	if level != null:
		level.set_meta("chunk_active", active.size())

func _populate(holder: Node3D, data) -> Dictionary:
	if data.has_terrain():
		return _populate_outdoor(holder, data)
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

	# 旅馆井字梁：深胡桃木梁每 8 米一道，压在奶白石膏平顶上。
	# 平顶 + 一排日光灯盘是办公室的读法，加了梁才是 1930 年代酒店。
	# 只建到本块倒数第二根：最后一条边界由东/南邻块自己建，
	# 两边都建会在接缝处叠一层共面梁，走进去是一条闪的缝。
	if _mats.has("wainscot"):
		var bmb := Geom.Builder.new()
		bmb.mat = _mats["wainscot"]
		bmb.want_tangents = false
		var ncell := int(round(S / cell))
		var bw := 0.22
		var bd := 0.18
		var bi := 0
		while bi < ncell:
			var bpx := float(bi) * cell
			bmb.box(Vector3(bpx - bw * 0.5, H - bd, 0),
					Vector3(bpx + bw * 0.5, H, S))
			var bpz := float(bi) * cell
			bmb.box(Vector3(0, H - bd, bpz - bw * 0.5),
					Vector3(S, H, bpz + bw * 0.5))
			bi += 2
		# 梁不投影：梁挂在灯盘和吊灯上方，一投影就在平顶上拉出大片
		# 斜向黑影，远看像天花板自己折了一道。
		var bmi := _add_builder(holder, bmb)
		if bmi != null:
			bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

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
	# 墙裙只在有专属材质的层开（目前是 L5）。别的层 _bsc 留空，
	# _trim_h/_trim_v 里用 _wainscot 短路，不产生任何几何。
	_wainscot = _mats.has("wainscot")
	# 1930 年代高级旅馆：门 2.55 米、腰线 1.28 米。普通层沿用 2.18 / 1.03。
	_door_h = 2.55 if _wainscot else DOOR_H
	_rail_y = 1.28 if _wainscot else RAIL_Y
	if _wainscot:
		_bsc = Geom.Builder.new()
		_bsc.mat = _mats["wainscot"]
		_bsc.want_tangents = false
		_cvb = Geom.Builder.new()
		_cvb.mat = _mats["canvas"]
		_cvb.want_tangents = false
		_mvb = Geom.Builder.new()
		_mvb.mat = _mats.get("picture_mat", _mats["canvas"])
		_mvb.want_tangents = false
		_glow = Geom.Builder.new()
		_glow.mat = _mats.get("bulb", _mats["fixture"])
		_glow.want_tangents = false
	else:
		_bsc = null
		_cvb = null
		_mvb = null
		_glow = null
	if _mats.has("brass"):
		_brb = Geom.Builder.new()
		_brb.mat = _mats["brass"]
		_brb.want_tangents = false
	else:
		_brb = null
	var bb := Geom.Builder.new()
	bb.mat = _mats["beam"]
	bb.want_tangents = false

	_build_wall_rows(wb, tb, holder, data, cell, H)
	_build_wall_cols(wb, tb, holder, data, cell, H)
	_build_structures(wb, tb, holder, data, cell, H)
	_build_soffits(holder, data, cell, H)
	# 旅馆层跳过工业配件：墙角护条、插座、明装管线是 L0/L1 的办公室语言，
	# 挂到桃花心木墙裙上就是一堆白方块。
	if bool(def.get("detail_fitout", false)) and not _wainscot:
		Fitout.build(holder, data, cell, H, _mats)
	_mark("walls")

	# 吊顶 T 型龙骨。灯盘壳体也并进 beam builder，省 draw call。
	# 按格取吊顶高度：下沉吊顶的格低 0.42 米，龙骨跟着压下来。
	# 同高度的连续格合并成一根长条，平地吊顶时仍然只有十几根，
	# 不会因为逐格建龙骨把顶点数翻十倍。
	for lz in range(Grid.CHUNK_CELLS):
		var lx := 0
		while lx < Grid.CHUNK_CELLS:
			var cy := float(data.ceil_y_at(lx, lz))
			var lx2 := lx
			while lx2 + 1 < Grid.CHUNK_CELLS \
					and absf(float(data.ceil_y_at(lx2 + 1, lz)) - cy) < 0.001:
				lx2 += 1
			bb.box(Vector3(float(lx) * cell - 0.030, cy - 0.035, float(lz) * cell - 0.030),
				Vector3(float(lx2 + 1) * cell + 0.030, cy - 0.005, float(lz) * cell + 0.030))
			lx = lx2 + 1
	for lx in range(Grid.CHUNK_CELLS):
		var lz := 0
		while lz < Grid.CHUNK_CELLS:
			var cy2 := float(data.ceil_y_at(lx, lz))
			var lz2 := lz
			while lz2 + 1 < Grid.CHUNK_CELLS \
					and absf(float(data.ceil_y_at(lx, lz2 + 1)) - cy2) < 0.001:
				lz2 += 1
			bb.box(Vector3(float(lx) * cell - 0.030, cy2 - 0.035, float(lz) * cell),
				Vector3(float(lx) * cell + 0.030, cy2 - 0.005, float(lz2 + 1) * cell))
			lz = lz2 + 1

	# LOOK5 灯盘：壳体（并入龙骨 mesh）+ 深色边框 + 独立漫射罩（自发光）。
	# 旧版漫射罩顶面与壳体底面完全共面（都从 lp.y+0.010 起），深度测试打架，
	# 从下面看是一块死白的塑料片，自发光根本看不出。
	# 现在从上到下：壳体 H-0.055 → 深色边框 H-0.078 → 漫射罩 H-0.100，
	# 白灯盘外面留一圈 2 厘米的深色铝框，天花板上才认得出这是一盏灯，
	# 而不是天花板自己发白。
	var fx_b := Geom.Builder.new()
	fx_b.mat = _mats["fixture"]
	fx_b.want_tangents = false
	var frame_b := Geom.Builder.new()
	frame_b.mat = _mats["fixture_frame"]
	frame_b.want_tangents = false
	# 吊灯铜架单独一个 builder：大堂那盏灯和走廊的荧光灯盘不是一件东西。
	var ch_b := Geom.Builder.new()
	ch_b.mat = _mats.get("brass", _mats["trim"])
	ch_b.want_tangents = false
	var bulb_b := Geom.Builder.new()
	bulb_b.mat = _mats.get("bulb", _mats["fixture"])
	bulb_b.want_tangents = false
	for ld in data.lights:
		var lc: Vector2i = ld["cell"]
		var lp := Grid.local_cell_center(lc, def)
		# 灯盘跟着这一格的吊顶走：下沉吊顶下面的灯盘要一起压下来，
		# 否则灯盘会埋进下沉板里，只剩一块看不见的亮斑。
		lp.y = float(data.ceil_y_at(lc.x, lc.y))
		if str(ld.get("kind", "")) == "chandelier":
			_chandelier(ch_b, bulb_b, lp)
			continue
		if _wainscot:
			_hotel_pendant(ch_b, bulb_b, lp)
			continue
		# 壳体：1.32×0.68，贴顶
		bb.box(lp + Vector3(-0.66, -0.055, -0.34), lp + Vector3(0.66, 0.015, 0.34))
		# 深色铝边框：1.28×0.64，压在壳体下沿
		frame_b.box(lp + Vector3(-0.64, -0.078, -0.32), lp + Vector3(0.64, -0.052, 0.32))
		# 两根灯管：各 1.12×0.21，中间留 10 厘米暗缝，缝里露出的是深色边框。
		# 一整块白色漫射板在天花板上就是一块白塑料；两根管才是荧光灯盘的识别特征。
		for tz in [-0.155, 0.155]:
			fx_b.box(lp + Vector3(-0.56, -0.100, tz - 0.105),
					lp + Vector3(0.56, -0.074, tz + 0.105))

	_add_builder(holder, tb)
	if _wainscot and _bsc != null:
		_add_builder(holder, _bsc)
		_add_builder(holder, _cvb)
		_add_builder(holder, _mvb)
		_add_builder(holder, _glow)
	if _brb != null:
		_add_builder(holder, _brb)
	# 吊灯/吸顶灯的铜件不投影：光源就贴在灯架里，平方反比下会把
	# 灯架自己的轮廓投到天花板上，一大块黑影糊在正上方。
	var chmi := _add_builder(holder, ch_b)
	if chmi != null:
		chmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bmi2 := _add_builder(holder, bulb_b)
	if bmi2 != null:
		bmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_builder(holder, bb)
	_add_builder(holder, frame_b)
	var fx_mi := _add_builder(holder, fx_b)
	if fx_mi != null:
		# 停电时灯管面罩必须一起灭：只关 OmniLight 的话，漫射罩是 unshaded
		# 自发光，画面里仍然是一排亮白条。分块层的灯不归 DetailBuilder 管，
		# 得在这里自己进组。
		fx_mi.add_to_group("light_diffusers")
		# 停电期间才流入的块，灯盘一出生就得是灭的，否则走到下一段走廊
		# 又是亮的；此时停电开始那一刻的整组隐藏已经过去，没人会再关它。
		if level != null and bool(level.get("blackout")):
			fx_mi.visible = false
	# 墙碰撞：整块合成一个三角网格形状，省掉每段墙一个 BoxShape3D。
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
	# 旅馆层不铺污渍。Wikidot 对 L5 的定调是"异常整洁、会自己变干净"，
	# 满地水渍和油污正好相反。
	if not _wainscot:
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
		# 光源放在离地 1.6 米（灯盘下方约 1.4 米）。这是把点光源当"面光源"用：
		# 贴顶放时，0.3 米外的天花板会吃到平方反比的极端亮度，整片上过曝，
		# 白灯盘和白天花板糊在一起，看过去就是"一块白塑料"。
		# 挪到房间中段后，天花板和地面各拿到一半照度，灯盘才是天花板上最亮的东西。
		lp2.y = maxf(H * 0.5, 1.60)
		# 吊灯的光源放在灯架中段，不是贴顶：否则天花板被平方反比打到过曝，
		# 而地面还是黑的，正好和"大堂要亮"相反。
		if str(ld.get("kind", "")) == "chandelier":
			lp2.y = H - 0.50 * clampf((H - 3.05) / 0.78, 1.0, 2.8)
		elif _wainscot and str(ld.get("kind", "")) != "sconce":
			# 旅馆小吊灯：灯球在 H-0.37k 一带，光源跟着下移。
			lp2.y = H - 0.40 * clampf((H - 2.75) / 0.46, 1.0, 4.0)
		elif str(ld.get("kind", "")) == "sconce":
			# 壁灯：光源贴在墙上 1.95 米高，没有天花灯盘几何。
			lp2.y = float(ld.get("y", 1.95))
		# 暖白荧光：蓝通道留到 0.82。0.75 时整层被染成单黄，墙纸的
		# 奶油色被吃掉，天花板的白色矿棉板也发黄，像蒙了一层旧滤镜。
		var warm := Color(1.0, 0.96, 0.82)
		# L1 的顶灯是冷白荧光灯管；其它分块层继续沿用原来的暖色默认值。
		if str(def.get("id", "")) == "L1":
			warm = def.get("light_col", warm)
		# 避免全场均匀平光：同一层里的荧光管也有老化差。按世界格点哈希给每盏灯
		# ±18% 亮度起伏，约 12% 的灯管明显偏暗（老化/半坏的管，Wikidot 里
		# L0/L1/L2 的灯本就明暗不齐、偶有失效）。用全局格点坐标参与哈希，
		# 块边界两侧的灯拿到确定值，同种子同结果，联机一致。
		var gx: int = int(data.cx) * Grid.CHUNK_CELLS + lc2.x
		var gz: int = int(data.cz) * Grid.CHUNK_CELLS + lc2.y
		var jitter := Grid.hash01(seed, gx, gz, 0x3E1A7B) * 2.0 - 1.0
		var age := Grid.hash01(seed, gx, gz, 0x5C0F32)
		var wear := 1.0 + 0.18 * jitter
		if age < 0.12:
			wear *= 0.55
		var l := OmniLight3D.new()
		l.light_color = warm if int(ld.get("color", 0)) == 0 else Color(1.0, 0.25, 0.18)
		l.light_energy = float(ld.get("energy", 1.6)) * wear
		l.omni_range = float(ld.get("range", 10.5))
		# LOOK5：衰减指数从 0.60 提到 1.15。0.60 的光几乎不随距离衰减，
		# 一片区域被几盏灯摊成一块均匀的亮板，地上没有光池；
		# 1.15 接近平方反比，灯下亮、灯之间暗，纵深才读得出来。
		l.omni_attenuation = 1.15
		l.light_specular = 0.35
		l.shadow_enabled = false
		l.position = lp2
		holder.add_child(l)
		lights.append(l)
		if level != null:
			level.lights_all.append(l)
		if str(ld.get("kind", "")) == "sconce":
			continue
		var flick := bool(ld.get("flicker", false))
		if flick:
			# 闪烁灯盘：只盖住两根灯管，不能铺一整个 1.12×0.52 的白面。
			# 旧版是一整块平面，正好把两根管和中间的暗缝全糊掉，
			# 从下面看就是一块不会发光的白板——用户说的"像块白塑料"。
			var fm := _fixture_material()
			# 灯罩自发光跟着灯的亮度走：老化偏暗的灯管，灯罩本身也要暗一档，
			# 否则地面光池暗了、头顶灯盘还一样刺眼，看着不像是同一盏灯。
			fm.emission_energy_multiplier *= wear
			var fl_b := Geom.Builder.new()
			fl_b.mat = fm
			fl_b.want_tangents = false
			for tz in [-0.155, 0.155]:
				fl_b.box(Vector3(-0.56, -0.002, tz - 0.105), Vector3(0.56, 0.0, tz + 0.105))
			var fmi2 := fl_b.build(fm)
			fmi2.position = Vector3(lp2.x,
				float(data.ceil_y_at(lc2.x, lc2.y)) - 0.102, lp2.z)
			fmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fmi2.add_to_group("light_diffusers")
			if level != null and bool(level.get("blackout")):
				fmi2.visible = false
			holder.add_child(fmi2)
			flickers.append({"l": l, "base": l.light_energy,
				"seed": Grid.hash01(seed, data.cx, data.cz, 0x51F15EED) * 100.0, "fx": fmi2,
				"mat": fm, "fx_base": fm.emission_energy_multiplier})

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

# =====================================================================================
# 室外层：高度场 -> 网格 / 碰撞 / 地貌构件
# =====================================================================================

func _populate_outdoor(holder: Node3D, data) -> Dictionary:
	_pt = Time.get_ticks_usec()
	var kit := str(data.outdoor_kit)
	if kit == "suburb":
		return _populate_suburb(holder, data)
	if kit == "field":
		return _populate_field(holder, data)
	if kit == "city":
		return _populate_city(holder, data)
	var mats := _outdoor_materials(kit)
	var builders := {}
	_out_terrain_builders(data, mats, builders, false)
	var ceil_builders := {}
	if not data.ceil_terrain.is_empty():
		_out_terrain_builders(data, mats, ceil_builders, true)
	# 地形碰撞只取地板。洞顶在头顶 3 米以上，玩家跳不上去，
	# 把顶棚几千个三角形塞进 ConcavePolygonShape3D 纯属浪费。
	var collision := PackedVector3Array()
	if kit == "cave":
		# 洞穴地板渲染用 8×8（3.1 米一格），碰撞仍按 19×19 全分辨率重建，
		# 保住手感，又不让 256 个四边形占满建块预算。
		collision = _out_floor_collision(data)
	else:
		for key in builders.keys():
			collision.append_array((builders[key] as Geom.Builder).verts)
	for key in builders.keys():
		var b: Geom.Builder = builders[key]
		var mi := _add_builder(holder, b)
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for key in ceil_builders.keys():
		var cb: Geom.Builder = ceil_builders[key]
		var cmi := _add_builder(holder, cb)
		if cmi != null:
			cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mark("terrain")

	if not collision.is_empty():
		var body := StaticBody3D.new()
		body.collision_layer = Geom.LAYER_WORLD
		body.collision_mask = 0
		holder.add_child(body)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(collision)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	_mark("collision")

	if bool(data.water_on):
		_out_water(holder, data, mats)
	_mark("water")

	_out_features(holder, data, mats)
	_mark("features")

	var lights: Array = []
	var flickers: Array = []
	for ld in data.lights:
		var l := OmniLight3D.new()
		l.light_color = _out_light_color(int(ld.get("color", 0)))
		l.light_energy = float(ld.get("energy", 1.0))
		l.omni_range = float(ld.get("range", 8.0))
		l.omni_attenuation = 0.72
		l.shadow_enabled = false
		l.position = ld.get("pos", Vector3.ZERO)
		holder.add_child(l)
		lights.append(l)
		if level != null:
			level.lights_all.append(l)
		if bool(ld.get("flicker", false)):
			flickers.append({
				"l": l, "base": l.light_energy,
				"seed": Grid.hash01(seed, data.cx, data.cz, 0x51F15EED) * 100.0,
				"fx": null,
			})
	if level != null:
		for f in flickers:
			level.flickers.append(f)
	_mark("lights")

	_add_props(holder, data, data.cell)
	_add_loot(holder, data, data.cell)
	_mark("props")

	var walk := _out_walk_points(holder, data)
	var ent := _out_spawn_entity(holder, data, walk)
	_mark("entity")
	return {"data": data, "walk": walk, "lights": lights, "flickers": flickers, "entity": ent}

# =====================================================================================
# L9 郊区：平地 + 街道板 + 可进入的住宅 + 前后院
# =====================================================================================

## 郊区块的组装顺序与室外层不同：草坪是一整张平面（郊区全平），
## 街道/人行道/路缘是几块薄板，房屋与围栏按材质合批。这样每块只有
## 十几个 MeshInstance，不会因为两栋房子变成几百个节点。
func _populate_suburb(holder: Node3D, data) -> Dictionary:
	_pt = Time.get_ticks_usec()
	var mats := _outdoor_materials("suburb")
	var S := float(data.size)

	var pm := PlaneMesh.new()
	pm.size = Vector2(S, S)
	var lawn := MeshInstance3D.new()
	lawn.mesh = pm
	lawn.material_override = mats["lawn"]
	lawn.position = Vector3(S * 0.5, 0.0, S * 0.5)
	lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lawn.name = "SuburbLawn"
	holder.add_child(lawn)

	# 平地碰撞用一个盒子，省掉把 289 个地形四边形塞进凹多边形。
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	holder.add_child(body)
	_add_box_shape(body, Vector3(0.0, -0.40, 0.0), Vector3(S, 0.0, S))
	_mark("terrain")

	var fb := {}
	_sub_roads(data, mats, fb)
	_sub_features(holder, data, mats, fb, body)
	_mark("features")

	# 只把真正挡人的几何并进碰撞：墙、金属杆件与树干。围栏每段单独建盒子；
	# 路面/人行道只有几厘米高，合进去会在脚下形成一道小台阶。
	var collision := PackedVector3Array()
	for key in fb.keys():
		var b: Geom.Builder = fb[key]
		var mi := _add_builder(holder, b)
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if key in ["wall", "metal", "bark"]:
				collision.append_array(b.verts)
	if not collision.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(collision)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	_mark("collision")

	var lights: Array = []
	var flickers: Array = []
	for ld in data.lights:
		var l := OmniLight3D.new()
		l.light_color = _out_light_color(int(ld.get("color", 0)))
		l.light_energy = float(ld.get("energy", 1.0))
		l.omni_range = float(ld.get("range", 8.0))
		# 衰减稍陡，光会落在灯下与窗前，不会把整条街摊平。
		l.omni_attenuation = 0.85
		l.shadow_enabled = false
		l.position = ld.get("pos", Vector3.ZERO)
		holder.add_child(l)
		lights.append(l)
		if level != null:
			level.lights_all.append(l)
		if bool(ld.get("flicker", false)):
			flickers.append({
				"l": l, "base": l.light_energy,
				"seed": Grid.hash01(seed, data.cx, data.cz, 0x51F15EED) * 100.0,
				"fx": null,
			})
	if level != null:
		for f in flickers:
			level.flickers.append(f)
	_mark("lights")

	_add_props(holder, data, data.cell)
	_add_loot(holder, data, data.cell)
	_mark("props")

	var walk := _out_walk_points(holder, data)
	_mark("walk")
	return {"data": data, "walk": walk, "lights": lights, "flickers": flickers}

# =====================================================================================
# L10 麦田：缓坡高度场 + 作物 MultiMesh + 树篱/田埂/土路/农舍
# =====================================================================================

func _populate_field(holder: Node3D, data) -> Dictionary:
	_pt = Time.get_ticks_usec()
	var mats := _outdoor_materials("field")

	var builders := {}
	_out_terrain_builders(data, mats, builders, false)
	var collision := PackedVector3Array()
	for key in builders.keys():
		var b: Geom.Builder = builders[key]
		var mi := _add_builder(holder, b)
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# 渲染网格 5.2 m 一格，碰撞单独按 19×19 全分辨率重建。
	collision = _out_floor_collision(data)
	_mark("terrain")

	if bool(data.water_on):
		_out_water(holder, data, mats)
	_mark("water")

	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	holder.add_child(body)

	var fb := {}
	collision.append_array(_field_features(holder, data, mats, fb, body))
	for key in fb.keys():
		var b2: Geom.Builder = fb[key]
		var mi2 := _add_builder(holder, b2)
		if mi2 != null:
			mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mark("features")

	if not collision.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(collision)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	_mark("collision")

	var lights: Array = []
	var flickers: Array = []
	for ld in data.lights:
		var l := OmniLight3D.new()
		l.light_color = _out_light_color(int(ld.get("color", 0)))
		l.light_energy = float(ld.get("energy", 1.0))
		l.omni_range = float(ld.get("range", 8.0))
		# 衰减优先读灯光数据：城市街灯写 att=1.7~1.8，麦田马灯写 1.15。
		# 兜底沿用合并前的 1.15，麦田与郊区不会被城市的衰减值带偏。
		l.omni_attenuation = float(ld.get("att", 1.15))
		l.light_specular = 0.35
		l.shadow_enabled = false
		l.position = ld.get("pos", Vector3.ZERO)
		holder.add_child(l)
		lights.append(l)
		if level != null:
			level.lights_all.append(l)
		if bool(ld.get("flicker", false)):
			flickers.append({
				"l": l, "base": l.light_energy,
				"seed": Grid.hash01(seed, data.cx, data.cz, 0x51F15EED) * 100.0,
				"fx": null,
			})
	if level != null:
		for f in flickers:
			level.flickers.append(f)
	_mark("lights")

	_add_props(holder, data, data.cell)
	_mark("props")
	_add_loot(holder, data, data.cell)
	_mark("loot")

	var walk := _out_walk_points(holder, data)
	_mark("walk")
	return {"data": data, "walk": walk, "lights": lights, "flickers": flickers}

# =====================================================================================
# L11 不夜城：沥青路网 + 人行道 + 四象限楼宇/停车场 + 中央广场
# =====================================================================================

const CITY_ROAD_HALF := 4.0
const CITY_WALK_W := 2.4
const CITY_CURB_W := 0.16
const CITY_PLAZA_HALF := 4.0
const CITY_PLAZA_C := 22.0
const CITY_GROUND_H := 3.0
const CITY_FLOOR_H := 3.2

func _populate_city(holder: Node3D, data) -> Dictionary:
	_pt = Time.get_ticks_usec()
	var mats := _outdoor_materials("city")
	var S := float(data.size)

	# 地面只铺一层顶面。城市没有高度起伏，整块一张平面即可；
	# 沥青、人行道、广场板全部叠在它上面，接缝两侧尺寸写死。
	var fb := {}
	var gb := _ob("plaza", mats, fb)
	gb.box(Vector3(0.0, -0.40, 0.0), Vector3(S, 0.0, S), 4)

	_city_roads(data, mats, fb)
	_mark("terrain")

	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	holder.add_child(body)
	_add_box_shape(body, Vector3(0.0, -0.60, 0.0), Vector3(S, 0.0, S))

	for f in data.features:
		match str(f.get("type", "")):
			"streetlamp":
				_city_lamp(f, mats, fb)
			"tree":
				_city_tree(f, mats, fb)
			"planter":
				_city_planter(f, mats, fb)
			"bench":
				_city_bench(f, mats, fb)
			"manhole":
				_add_disk(_ob("metal", mats, fb), f.get("pos", Vector3.ZERO),
					float(f.get("r", 0.46)), 10)
			"building":
				_city_building(f, mats, fb)
			"parking":
				_city_parking(f, mats, fb)
			"barricade":
				_city_barricade(f, mats, fb)
			"memorial":
				_city_memorial(f, mats, fb)
	_mark("features")

	# 碰撞只取楼体与底商隔墙。路面 3~10 cm 高，合进凹多边形会在脚下
	# 形成一道小台阶；灯杆、树干、长椅、花池单独用盒子兜住。
	# 每个盒子固定 36 个顶点；整盒都在 3.05 m 以上的上层体量玩家碰不到
	# （角色胶囊高 1.8 m，底商墙到 3.0 m 已经封顶），不进碰撞。
	# 实测 collision 段 0.40 -> 0.28 ms/块，碰撞行为在可达高度内不变。
	var collision := PackedVector3Array()
	for key in ["wall_a", "wall_b"]:
		if not fb.has(key):
			continue
		var wv: PackedVector3Array = (fb[key] as Geom.Builder).verts
		var wn := wv.size()
		var wi := 0
		while wi + 35 < wn:
			if wv[wi + 35].y <= 3.05:
				collision.append_array(wv.slice(wi, wi + 36))
			wi += 36
		if wi < wn:
			collision.append_array(wv.slice(wi, wn))
	if not collision.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(collision)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	_city_feature_bodies(data, body)
	_mark("collision")

	for key in fb.keys():
		var b: Geom.Builder = fb[key]
		var mi := _add_builder(holder, b)
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mark("mesh")

	var lights: Array = []
	var flickers: Array = []
	for ld in data.lights:
		var l := OmniLight3D.new()
		l.light_color = _out_light_color(int(ld.get("color", 0)))
		l.light_energy = float(ld.get("energy", 1.0))
		l.omni_range = float(ld.get("range", 8.0))
		# 衰减优先读灯光数据：城市街灯写 att=1.7~1.8，麦田马灯写 1.15。
		# 兜底沿用合并前的 1.15，麦田与郊区不会被城市的衰减值带偏。
		l.omni_attenuation = float(ld.get("att", 1.15))
		l.light_specular = 0.35
		l.shadow_enabled = false
		l.position = ld.get("pos", Vector3.ZERO)
		holder.add_child(l)
		lights.append(l)
		if level != null:
			level.lights_all.append(l)
		if bool(ld.get("flicker", false)):
			flickers.append({
				"l": l, "base": l.light_energy,
				"seed": Grid.hash01(seed, data.cx, data.cz, 0x51F15EED) * 100.0,
				"fx": null,
			})
	if level != null:
		for f in flickers:
			level.flickers.append(f)
	_mark("lights")

	_add_props(holder, data, data.cell)
	_mark("props")
	_add_loot(holder, data, data.cell)
	_mark("loot")

	var walk := _out_walk_points(holder, data)
	_mark("walk")
	return {"data": data, "walk": walk, "lights": lights, "flickers": flickers}

func _field_features(holder: Node3D, data, mats: Dictionary, fb: Dictionary,
		body: StaticBody3D) -> PackedVector3Array:
	var collision := PackedVector3Array()
	var crops: Array = []
	var crop_ms := 0.0
	var hedge_ms := 0.0
	for f in data.features:
		var t0 := Time.get_ticks_usec()
		match str(f.get("type", "")):
			"road":
				_field_road(f, data, mats, fb)
			"hedge":
				_field_hedge(f, data, mats, fb, body)
				hedge_ms += float(Time.get_ticks_usec() - t0) / 1000.0
			"bund":
				_field_bund(f, data, mats, fb)
			"building":
				collision.append_array(_field_building(f, data, mats, fb))
			"fence":
				_field_fence(f, data, mats, fb, body)
			"crop_plot":
				crops.append(f)
	if not crops.is_empty():
		var t1 := Time.get_ticks_usec()
		_field_crops(holder, data, mats, crops)
		crop_ms += float(Time.get_ticks_usec() - t1) / 1000.0
	prof["crops"] = float(prof.get("crops", 0.0)) + crop_ms
	prof["hedges"] = float(prof.get("hedges", 0.0)) + hedge_ms
	return collision

## 车辙贴在高度场上，每隔一个细采样段铺一块四边形。
func _field_road(f: Dictionary, data, mats: Dictionary, fb: Dictionary) -> void:
	var b := _ob("track", mats, fb)
	var axis := int(f.get("axis", 0))
	var edge := float(f.get("edge", 0.0))
	var S := float(data.size)
	var step := float(data.cell) / float(Data.TERRAIN_SUB) * 2.0
	var n := int(round(S / step))
	var inward := 1.0 if edge < 0.5 else -1.0
	var off := 1.10
	var w := 0.90
	for k in range(n):
		var a := float(k) * step
		var c := float(k + 1) * step
		if axis == 0:
			var x := edge + inward * off
			var h0 := _terrain_h(data, x, a)
			var h1 := _terrain_h(data, x, c)
			b.quad(Vector3(x + w * 0.5, h0 + 0.10, a), Vector3(x + w * 0.5, h1 + 0.10, c),
				Vector3(x - w * 0.5, h1 + 0.10, c), Vector3(x - w * 0.5, h0 + 0.10, a),
				Vector3.UP)
		else:
			var z := edge + inward * off
			var h0 := _terrain_h(data, a, z)
			var h1 := _terrain_h(data, c, z)
			# axis 1 原绕向已是从上方看 CW，保持不变；axis 0 旧写法是 CCW。
			b.quad(Vector3(a, h0 + 0.10, z - w * 0.5), Vector3(c, h1 + 0.10, z - w * 0.5),
				Vector3(c, h1 + 0.10, z + w * 0.5), Vector3(a, h0 + 0.10, z + w * 0.5),
				Vector3.UP)

## 树篱：只建本块负责的那两条奇数边界，中央留一个能走人的缺口。
func _field_hedge(f: Dictionary, data, mats: Dictionary, fb: Dictionary,
		body: StaticBody3D) -> void:
	var axis := int(f.get("axis", 0))
	var line := float(f.get("x", 0.0)) if axis == 0 else float(f.get("z", 0.0))
	var gap0 := float(f.get("gap0", -1.0))
	var gap1 := float(f.get("gap1", -1.0))
	var S := float(data.size)
	var sv0 := int(f.get("seed", 0))
	var shrub := _ob("hedge", mats, fb)
	var bark := _ob("bark", mats, fb)
	var segs: Array = [[0.0, gap0], [gap1, S]]
	for seg in segs:
		var a := float(seg[0])
		var b := float(seg[1])
		if b - a < 0.8:
			continue
		var n := maxi(1, int((b - a) / 1.55))
		for k in range(n):
			var t := lerpf(a, b, (float(k) + 0.5) / float(n))
			var lx := line if axis == 0 else t
			var lz := t if axis == 0 else line
			var y := _terrain_h(data, lx, lz)
			var sv := sv0 + k * 7
			for m in range(2):
				var ox := (Grid.noise01(sv, m, 1, 0xA101) - 0.5) * 1.05
				var oz := (Grid.noise01(sv, m, 2, 0xA102) - 0.5) * 1.05
				var r := 0.52 + Grid.noise01(sv, m, 3, 0xA103) * 0.42
				var yy := y + 0.55 + Grid.noise01(sv, m, 4, 0xA104) * 0.55
				_add_octa(shrub, Vector3(lx + ox, yy, lz + oz), r, sv + m * 13)
		# 碰撞按 5 米一段做一个盒子，玩家不会穿过树篱，也不会被上百个
		# 小盒子拖慢物理。
		var nc := maxi(1, int((b - a) / 5.0))
		for k in range(nc):
			var t0 := lerpf(a, b, float(k) / float(nc))
			var t1 := lerpf(a, b, float(k + 1) / float(nc))
			var lx := line if axis == 0 else (t0 + t1) * 0.5
			var lz := (t0 + t1) * 0.5 if axis == 0 else line
			var y := _terrain_h(data, lx, lz)
			var size := Vector3(1.10, 1.35, t1 - t0) if axis == 0 else Vector3(t1 - t0, 1.35, 1.10)
			_field_box(body, Vector3(lx, y + 0.62, lz), size)
		# 树：沿着树篱每 8 米一株，约一半概率。
		var nt := int((b - a) / 8.0)
		for k in range(nt):
			if Grid.noise01(sv0, k, 6, 0xA105) > 0.52:
				continue
			var t2 := a + (float(k) + 0.5) * 8.0 + (Grid.noise01(sv0, k, 7, 0xA106) - 0.5) * 2.4
			if t2 < a + 0.5 or t2 > b - 0.5:
				continue
			var lx2 := line if axis == 0 else t2
			var lz2 := t2 if axis == 0 else line
			var y2 := _terrain_h(data, lx2, lz2)
			var th := 3.8 + Grid.noise01(sv0, k, 8, 0xA107) * 2.4
			_add_oriented_box(bark, Vector3(lx2, y2 + th * 0.5, lz2),
				Vector3(0.34, th, 0.34), Vector3.ZERO)
			# 树冠先在树干中上部铺一团大的，再叠三团小的。之前三团都
			# 悬在树干顶上方，远看像插在棍子上的菱形。
			var cb := y2 + th * 0.66
			_add_octa(shrub, Vector3(lx2, cb, lz2), 2.15, sv0 + k * 31)
			for m in range(3):
				var ox2 := (Grid.noise01(sv0, k * 3 + m, 9, 0xA108) - 0.5) * 2.6
				var oz2 := (Grid.noise01(sv0, k * 3 + m, 10, 0xA109) - 0.5) * 2.6
				var r2 := 1.15 + Grid.noise01(sv0, k * 3 + m, 11, 0xA10A) * 0.65
				_add_octa(shrub, Vector3(lx2 + ox2, cb + 0.75 + float(m) * 0.34,
					lz2 + oz2), r2, sv0 + k * 31 + m * 5)
			_add_octa(shrub, Vector3(lx2, cb + 1.78, lz2), 1.10, sv0 + k * 31 + 17)

## 田埂：贴着高度场的窄土垄，不参与碰撞（0.16 米，玩家直接跨过）。
func _field_bund(f: Dictionary, data, mats: Dictionary, fb: Dictionary) -> void:
	var b := _ob("dirt", mats, fb)
	var axis := int(f.get("axis", 0))
	var line := float(f.get("line", 0.0))
	var S := float(data.size)
	var step := float(data.cell)
	var n := int(round(S / step))
	for k in range(n):
		var a := float(k) * step
		var c := float(k + 1) * step
		if axis == 0:
			var h0 := _terrain_h(data, line, a)
			var h1 := _terrain_h(data, line, c)
			var y0 := minf(h0, h1) - 0.10
			var y1 := maxf(h0, h1) + 0.16
			b.box(Vector3(line - 0.48, y0, a), Vector3(line + 0.48, y1, c))
		else:
			var h0 := _terrain_h(data, a, line)
			var h1 := _terrain_h(data, c, line)
			var y0 := minf(h0, h1) - 0.10
			var y1 := maxf(h0, h1) + 0.16
			b.box(Vector3(a, y0, line - 0.48), Vector3(c, y1, line + 0.48))

func _field_box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = center
	body.add_child(cs)

## 农舍：墙、屋顶、门窗、马灯。墙体顶点返回给调用方，并入整块凹多边形碰撞。
func _field_building(f: Dictionary, data, mats: Dictionary, fb: Dictionary) -> PackedVector3Array:
	var kind := str(f.get("kind", "barn"))
	var x0 := float(f.get("x0", 0.0))
	var z0 := float(f.get("z0", 0.0))
	var x1 := float(f.get("x1", x0 + 8.0))
	var z1 := float(f.get("z1", z0 + 6.0))
	var H := float(f.get("h", 3.5))
	var y := float(f.get("y", 0.0))
	var door := str(f.get("door", "south"))
	var sv := int(f.get("seed", 0))
	var T := 0.18
	var wall := _ob("barn", mats, fb)
	var trim := _ob("trim", mats, fb)
	var roof := _ob("roof", mats, fb)
	var wood := _ob("wood", mats, fb)
	var glass := _ob("glass", mats, fb)

	var door_w := 3.0
	var door_h := 2.9
	if kind == "shed":
		door_w = 1.6
		door_h = 2.2
	elif kind == "stable":
		door_w = 0.0
		door_h = 0.0
	elif kind == "farmhouse":
		door_w = 1.1
		door_h = 2.1

	var yb := y - 0.60
	var yt := y + H
	var dx := (x0 + x1) * 0.5
	var dz := (z0 + z1) * 0.5
	var gap_s: Array = []
	var gap_n: Array = []
	if door == "south" and door_w > 0.0:
		gap_s = [[dx - door_w * 0.5, dx + door_w * 0.5]]
	if door == "north" and door_w > 0.0:
		gap_n = [[dx - door_w * 0.5, dx + door_w * 0.5]]

	# 四面墙。马厩的正面完全敞开，只留三根柱子和一根横梁。
	if kind == "stable" and door == "south":
		_field_wall_z(wall, z0, z0 + T, x0 + T, x1 - T, yb, yt, [], 0.0)
		_field_wall_x(wall, x0, x0 + T, z0 + T, z1 - T, yb, yt, [], 0.0)
		_field_wall_x(wall, x1 - T, x1, z0 + T, z1 - T, yb, yt, [], 0.0)
		for px in [x0 + T * 0.5, dx, x1 - T * 0.5]:
			wood.box(Vector3(px - 0.11, yb, z1 - 0.16), Vector3(px + 0.11, yt, z1), 63)
		wood.box(Vector3(x0, yt - 0.26, z1 - 0.16), Vector3(x1, yt, z1), 63)
	elif kind == "stable":
		_field_wall_z(wall, z1 - T, z1, x0 + T, x1 - T, yb, yt, [], 0.0)
		_field_wall_x(wall, x0, x0 + T, z0 + T, z1 - T, yb, yt, [], 0.0)
		_field_wall_x(wall, x1 - T, x1, z0 + T, z1 - T, yb, yt, [], 0.0)
		for px in [x0 + T * 0.5, dx, x1 - T * 0.5]:
			wood.box(Vector3(px - 0.11, yb, z0), Vector3(px + 0.11, yt, z0 + 0.16), 63)
		wood.box(Vector3(x0, yt - 0.26, z0), Vector3(x1, yt, z0 + 0.16), 63)
	else:
		_field_wall_z(wall, z0, z0 + T, x0 + T, x1 - T, yb, yt, gap_n, y + door_h)
		_field_wall_z(wall, z1 - T, z1, x0 + T, x1 - T, yb, yt, gap_s, y + door_h)
		_field_wall_x(wall, x0, x0 + T, z0 + T, z1 - T, yb, yt, [], 0.0)
		_field_wall_x(wall, x1 - T, x1, z0 + T, z1 - T, yb, yt, [], 0.0)

	# 转角柱：前后墙只铺到内墙面，转角会留一条 18 cm 的缝。
	for cx0 in [x0, x1 - T]:
		for cz0 in [z0, z1 - T]:
			wall.box(Vector3(cx0, yb, cz0), Vector3(cx0 + T, yt, cz0 + T), SIDE_FACES)

	# 门框：仅木条贴边，不缩窄通行宽度。
	if door_w > 0.0:
		var zf := z1 if door == "south" else z0
		trim.box(Vector3(dx - door_w * 0.5 - 0.09, y, zf - 0.10), Vector3(dx - door_w * 0.5, y + door_h + 0.08, zf + 0.10), 63)
		trim.box(Vector3(dx + door_w * 0.5, y, zf - 0.10), Vector3(dx + door_w * 0.5 + 0.09, y + door_h + 0.08, zf + 0.10), 63)
		trim.box(Vector3(dx - door_w * 0.5 - 0.09, y + door_h, zf - 0.10), Vector3(dx + door_w * 0.5 + 0.09, y + door_h + 0.08, zf + 0.10), 63)

	# 农舍两扇暗窗，贴在朝阳的那面墙上。
	if kind == "farmhouse":
		var zf2 := z1 + 0.015 if door == "south" else z0 - 0.015
		for k in range(2):
			var wx := lerpf(x0 + 1.1, x1 - 1.1, 0.22 + 0.56 * float(k))
			glass.box(Vector3(wx - 0.55, y + 1.15, zf2 - 0.02), Vector3(wx + 0.55, y + 1.95, zf2 + 0.02), 63)
			trim.box(Vector3(wx - 0.62, y + 1.08, zf2 - 0.03), Vector3(wx + 0.62, y + 1.15, zf2 + 0.03), 63)
			trim.box(Vector3(wx - 0.62, y + 1.95, zf2 - 0.03), Vector3(wx + 0.62, y + 2.02, zf2 + 0.03), 63)

	# 屋顶：谷仓/农舍人字坡，棚屋/马厩单坡。材质双面，屋里抬头能看到屋面。
	var ov := 0.42
	if kind == "barn" or kind == "farmhouse":
		var rh := 1.55 if kind == "barn" else 1.10
		_field_gable_roof(roof, x0, z0, x1, z1, yt, rh, ov)
		if kind == "barn":
			for k in range(3):
				var rz := lerpf(z0 + 0.6, z1 - 0.6, float(k) / 2.0)
				wood.box(Vector3(x0 + 0.2, yt - 0.20, rz - 0.07), Vector3(x1 - 0.2, yt - 0.08, rz + 0.07), 63)
	else:
		var rh2 := 0.78
		_field_shed_roof(roof, x0, z0, x1, z1, yt, rh2, ov, door == "south")
		# 马厩内部两道隔栏。
		if kind == "stable":
			for k in range(2):
				var sx := lerpf(x0 + 1.4, x1 - 1.4, float(k))
				wood.box(Vector3(sx - 0.05, y, z0 + 0.4), Vector3(sx + 0.05, y + 1.15, z1 - 0.9), 63)

	if int(f.get("lit", 0)) != 0:
		var lamp_y := y + 2.72
		var lamp := _ob("lamp", mats, fb)
		wood.box(Vector3(dx - 0.02, lamp_y + 0.20, dz - 0.02), Vector3(dx + 0.02, yt - 0.10, dz + 0.02), 63)
		lamp.box(Vector3(dx - 0.20, lamp_y - 0.08, dz - 0.20), Vector3(dx + 0.20, lamp_y + 0.16, dz + 0.20), 63)
		lamp.box(Vector3(dx - 0.14, lamp_y - 0.06, dz - 0.14), Vector3(dx + 0.14, lamp_y + 0.10, dz + 0.14), 63)

	# 墙体并入碰撞；门洞是真实的缺口，玩家可以走进去。
	return wall.verts.duplicate()

func _field_wall_z(b: Geom.Builder, z0: float, z1: float, xa: float, xb: float,
		yb: float, yt: float, gaps: Array, lintel: float) -> void:
	var cur := xa
	for g in gaps:
		var a := maxf(xa, float(g[0]))
		var c := minf(xb, float(g[1]))
		if c <= cur:
			continue
		if a > cur:
			b.box(Vector3(cur, yb, z0), Vector3(a, yt, z1), SIDE_FACES)
		if lintel > 0.1 and lintel < yt:
			b.box(Vector3(a, lintel, z0), Vector3(c, yt, z1), SIDE_FACES)
		cur = c
	if cur < xb:
		b.box(Vector3(cur, yb, z0), Vector3(xb, yt, z1), SIDE_FACES)

func _field_wall_x(b: Geom.Builder, x0: float, x1: float, za: float, zb: float,
		yb: float, yt: float, gaps: Array, lintel: float) -> void:
	var cur := za
	for g in gaps:
		var a := maxf(za, float(g[0]))
		var c := minf(zb, float(g[1]))
		if c <= cur:
			continue
		if a > cur:
			b.box(Vector3(x0, yb, cur), Vector3(x1, yt, a), SIDE_FACES)
		if lintel > 0.1 and lintel < yt:
			b.box(Vector3(x0, lintel, a), Vector3(x1, yt, c), SIDE_FACES)
		cur = c
	if cur < zb:
		b.box(Vector3(x0, yb, cur), Vector3(x1, yt, zb), SIDE_FACES)

func _field_gable_roof(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		y: float, rh: float, ov: float) -> void:
	var xc := (x0 + x1) * 0.5
	var ex0 := x0 - ov
	var ex1 := x1 + ov
	var ez0 := z0 - ov
	var ez1 := z1 + ov
	var nl := Vector3(-rh, xc - ex0, 0.0).normalized()
	var nr := Vector3(rh, ex1 - xc, 0.0).normalized()
	b.quad(Vector3(ex0, y, ez0), Vector3(ex0, y, ez1),
		Vector3(xc, y + rh, ez1), Vector3(xc, y + rh, ez0), nl)
	b.quad(Vector3(xc, y + rh, ez0), Vector3(xc, y + rh, ez1),
		Vector3(ex1, y, ez1), Vector3(ex1, y, ez0), nr)
	b.triangle(Vector3(ex0, y, ez0), Vector3(xc, y + rh, ez0),
		Vector3(ex1, y, ez0), Vector3(0.0, 0.0, -1.0))
	b.triangle(Vector3(ex0, y, ez1), Vector3(ex1, y, ez1),
		Vector3(xc, y + rh, ez1), Vector3(0.0, 0.0, 1.0))

func _field_shed_roof(b: Geom.Builder, x0: float, z0: float, x1: float, z1: float,
		y: float, rh: float, ov: float, front_south: bool) -> void:
	var ex0 := x0 - ov
	var ex1 := x1 + ov
	var ez0 := z0 - ov
	var ez1 := z1 + ov
	# front_south=true：南侧是低边，屋脊退到北侧。
	var yh := y + (0.0 if front_south else rh)
	var yl := y + (rh if front_south else 0.0)
	var n := Vector3(0.0, ez1 - ez0, -(yl - yh)).normalized()
	b.quad(Vector3(ex0, yh, ez0), Vector3(ex0, yl, ez1),
		Vector3(ex1, yl, ez1), Vector3(ex1, yh, ez0), n)
	if front_south:
		b.triangle(Vector3(x0, y, z0), Vector3(x0, y, z1), Vector3(x0, y + rh, z1), Vector3(-1.0, 0.0, 0.0))
		b.triangle(Vector3(x1, y, z0), Vector3(x1, y + rh, z1), Vector3(x1, y, z1), Vector3(1.0, 0.0, 0.0))
	else:
		b.triangle(Vector3(x0, y, z0), Vector3(x0, y, z1), Vector3(x0, y + rh, z0), Vector3(-1.0, 0.0, 0.0))
		b.triangle(Vector3(x1, y, z0), Vector3(x1, y + rh, z0), Vector3(x1, y, z1), Vector3(1.0, 0.0, 0.0))

## 院子栅栏：柱子跟着地形走，横杆取两端平均高度。
func _field_fence(f: Dictionary, data, mats: Dictionary, fb: Dictionary,
		body: StaticBody3D) -> void:
	var axis := int(f.get("axis", 0))
	var line := float(f.get("line", 0.0))
	var a := float(f.get("a", 0.0))
	var b := float(f.get("b", 0.0))
	var g0 := float(f.get("gap0", -1.0))
	var g1 := float(f.get("gap1", -1.0))
	var wood := _ob("wood", mats, fb)
	var segs: Array = [[a, g0], [g1, b]]
	for seg in segs:
		var s0 := float(seg[0])
		var s1 := float(seg[1])
		if s1 - s0 < 1.0:
			continue
		var n := maxi(2, int((s1 - s0) / 2.2) + 1)
		var prev := Vector3.ZERO
		var prev_y := 0.0
		for k in range(n):
			var t := lerpf(s0, s1, float(k) / float(n - 1))
			var lx := t if axis == 0 else line
			var lz := line if axis == 0 else t
			var y := _terrain_h(data, lx, lz)
			wood.box(Vector3(lx - 0.07, y - 0.10, lz - 0.07), Vector3(lx + 0.07, y + 1.15, lz + 0.07), 63)
			if k > 0:
				for ry in [0.48, 0.92]:
					var ryy: float = ry
					var ya := prev_y + ryy
					var yb := y + ryy
					wood.box(Vector3(minf(prev.x, lx) - 0.04, minf(ya, yb) - 0.035, minf(prev.z, lz) - 0.04),
						Vector3(maxf(prev.x, lx) + 0.04, maxf(ya, yb) + 0.035, maxf(prev.z, lz) + 0.04), 63)
				var my := (prev_y + y) * 0.5
				var cx := (prev.x + lx) * 0.5
				var cz := (prev.z + lz) * 0.5
				var size := Vector3(absf(lx - prev.x) + 0.10, 1.10, 0.12) if axis == 0 \
					else Vector3(0.12, 1.10, absf(lz - prev.z) + 0.10)
				_field_box(body, Vector3(cx, my + 0.55, cz), size)
			prev = Vector3(lx, y, lz)
			prev_y = y

## 作物：整块所有地块合并成一个 MultiMesh（同一作物）。
## 先把每株的变换收集到数组，再一次性开 MultiMesh，避免四块地各建一个节点。
func _field_crops(holder: Node3D, data, _mats: Dictionary, plots: Array) -> void:
	var mesh := _field_crop_mesh()
	if mesh == null:
		return
	var groups := {}
	for f in plots:
		var k := str(f.get("kind", "wheat"))
		if not groups.has(k):
			groups[k] = []
		(groups[k] as Array).append(f)
	# 灌溉渠整块只有一条，四块耕地共用，查一次就够。
	var ch_x := -1.0e9
	var ch_w := 0.0
	for cf in data.features:
		if str(cf.get("type", "")) == "channel":
			ch_x = float(cf.get("x", 0.0))
			ch_w = float(cf.get("w", 2.0))
			break
	for kind in groups.keys():
		var arr: Array = groups[kind]
		var origins := PackedVector3Array()
		var rots := PackedFloat32Array()
		var scales := PackedVector2Array()
		for f in arr:
			_field_crop_collect(f, data, origins, rots, scales, ch_x, ch_w)
		if origins.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = origins.size()
		for i in range(origins.size()):
			var sc: Vector2 = scales[i]
			var basis := Basis(Vector3.UP, float(rots[i])).scaled(Vector3(sc.x, sc.y, sc.x))
			mm.set_instance_transform(i, Transform3D(basis, origins[i]))
		mm.visible_instance_count = origins.size()
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _field_crop_mat(str(kind))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.name = "WheatPlot"
		holder.add_child(mmi)

func _field_crop_collect(f: Dictionary, data, origins: PackedVector3Array,
		rots: PackedFloat32Array, scales: PackedVector2Array,
		ch_x: float, ch_w: float) -> void:
	var x0 := float(f.get("x0", 0.0))
	var z0 := float(f.get("z0", 0.0))
	var x1 := float(f.get("x1", x0 + 8.0))
	var z1 := float(f.get("z1", z0 + 8.0))
	var w := x1 - x0
	var d := z1 - z0
	if w < 1.0 or d < 1.0:
		return
	var row := int(f.get("row", 0))
	var sv := int(f.get("seed", 0))
	# 每株实例是一个 2×2 的麦丛补丁（约 3.6 m 见方），所以间距按补丁算。
	# 这样覆盖率接近旧版整层 5.2 万株，但实例数只有四分之一。
	# 沿行 1.50 m、行距 1.75 m。每个补丁是同一行里的三丛，行向由 row 决定。
	var row_sp := 2.00
	var plant_sp := 2.00
	var nx := maxi(1, int(w / (plant_sp if row == 0 else row_sp)))
	var nz := maxi(1, int(d / (row_sp if row == 0 else plant_sp)))
	var count := nx * nz
	if count > 90:
		var k := sqrt(float(count) / 90.0)
		row_sp *= k
		plant_sp *= k
		nx = maxi(1, int(w / (plant_sp if row == 0 else row_sp)))
		nz = maxi(1, int(d / (row_sp if row == 0 else plant_sp)))
		count = nx * nz
	if count <= 0:
		return
	var hh := 0.58
	# 五路抖动都走 Grid.noise_u32 的同一套整数雪崩。把 seed 项提到循环外、
	# 每个实例只算一次 (ix, iz) 公共项，剩下五段雪崩直接展开。
	# 逐位结果与 Grid.noise01(sv, ix, iz, salt) 完全一致（同一公式、同一掩码）。
	var hs := (sv * 1274126177) & 0xFFFFFFFF
	for iz in range(nz):
		for ix in range(nx):
			var lx := x0 + (float(ix) + 0.5) * (plant_sp if row == 0 else row_sp)
			var lz := z0 + (float(iz) + 0.5) * (row_sp if row == 0 else plant_sp)
			var hb := (hs ^ (ix * 374761393) ^ (iz * 668265263)) & 0xFFFFFFFF
			var h1 := (hb ^ 0xB101) & 0xFFFFFFFF
			h1 = (h1 ^ (h1 >> 13)) & 0xFFFFFFFF
			h1 = (h1 * 1274126177) & 0xFFFFFFFF
			h1 = (h1 ^ (h1 >> 16)) & 0xFFFFFFFF
			var h2 := (hb ^ 0xB102) & 0xFFFFFFFF
			h2 = (h2 ^ (h2 >> 13)) & 0xFFFFFFFF
			h2 = (h2 * 1274126177) & 0xFFFFFFFF
			h2 = (h2 ^ (h2 >> 16)) & 0xFFFFFFFF
			lx += (float(h1 & 0xFFFFFF) / 16777216.0 - 0.5) * 0.28
			lz += (float(h2 & 0xFFFFFF) / 16777216.0 - 0.5) * 0.28
			if absf(lx - ch_x) < ch_w * 0.5 + 0.30:
				continue
			var y := _terrain_h(data, lx, lz)
			if y < float(data.water_y) + 0.18:
				continue
			var h3 := (hb ^ 0xB103) & 0xFFFFFFFF
			h3 = (h3 ^ (h3 >> 13)) & 0xFFFFFFFF
			h3 = (h3 * 1274126177) & 0xFFFFFFFF
			h3 = (h3 ^ (h3 >> 16)) & 0xFFFFFFFF
			var h4 := (hb ^ 0xB104) & 0xFFFFFFFF
			h4 = (h4 ^ (h4 >> 13)) & 0xFFFFFFFF
			h4 = (h4 * 1274126177) & 0xFFFFFFFF
			h4 = (h4 ^ (h4 >> 16)) & 0xFFFFFFFF
			var h5 := (hb ^ 0xB105) & 0xFFFFFFFF
			h5 = (h5 ^ (h5 >> 13)) & 0xFFFFFFFF
			h5 = (h5 * 1274126177) & 0xFFFFFFFF
			h5 = (h5 ^ (h5 >> 16)) & 0xFFFFFFFF
			var sc := 0.88 + float(h3 & 0xFFFFFF) / 16777216.0 * 0.24
			var sy := 0.92 + float(h4 & 0xFFFFFF) / 16777216.0 * 0.18
			var ang := (PI * 0.5 if row == 1 else 0.0) \
				+ (float(h5 & 0xFFFFFF) / 16777216.0 - 0.5) * 0.16
			origins.append(Vector3(lx, y + hh * sy - 0.02, lz))
			rots.append(ang)
			scales.append(Vector2(sc, sy))

func _field_crop_mesh() -> ArrayMesh:
	if _crop_mesh != null:
		return _crop_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := 0.65
	var hh := 0.58
	# 一行四丛，每丛三张交叉面。补丁沿行方向拉长，行距由实例间距控制。
	var offs := [Vector3(-2.40, 0.0, 0.0), Vector3(-0.80, 0.0, 0.0),
		Vector3(0.80, 0.0, 0.0), Vector3(2.40, 0.0, 0.0)]
	var phase := [0.0, 0.52, -0.38, 0.91]
	for ci in range(4):
		var c: Vector3 = offs[ci]
		for k in range(3):
			var a := float(phase[ci]) + float(k) * PI / 3.0
			var dx := cos(a) * hw
			var dz := sin(a) * hw
			var p0 := c + Vector3(-dx, -hh, -dz)
			var p1 := c + Vector3(dx, -hh, dz)
			var p2 := c + Vector3(dx, hh, dz)
			var p3 := c + Vector3(-dx, hh, -dz)
			var n := Vector3(-sin(a), 0.0, cos(a))
			st.set_normal(n)
			st.set_uv(Vector2(0, 1))
			st.add_vertex(p0)
			st.set_normal(n)
			st.set_uv(Vector2(1, 1))
			st.add_vertex(p1)
			st.set_normal(n)
			st.set_uv(Vector2(1, 0))
			st.add_vertex(p2)
			st.set_normal(n)
			st.set_uv(Vector2(0, 1))
			st.add_vertex(p0)
			st.set_normal(n)
			st.set_uv(Vector2(1, 0))
			st.add_vertex(p2)
			st.set_normal(n)
			st.set_uv(Vector2(0, 0))
			st.add_vertex(p3)
	_crop_mesh = st.commit()
	return _crop_mesh

func _field_crop_mat(kind: String) -> Material:
	var key := "fieldcrop:" + kind
	if _mats.has(key):
		return _mats[key]
	var sh: Shader = load("res://assets/shaders/wheat.gdshader")
	if sh == null:
		var fb := Geom.plain_material("fieldcrop_fb_" + kind,
			Color(0.78, 0.68, 0.38) if kind == "wheat" else Color(0.62, 0.68, 0.36), 0.95)
		_mats[key] = fb
		return fb
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("wheat_tex", Geom.wheat_albedo())
	m.set_shader_parameter("alpha_scissor", 0.42)
	m.set_shader_parameter("wind", 1.0)
	m.set_shader_parameter("tint_color",
		Color(1.0, 0.97, 0.80, 1.0) if kind == "wheat" else Color(0.84, 0.93, 0.68, 1.0))
	_mats[key] = m
	return m

## 路网：四条半幅车行道 + 人行道 + 路缘 + 中央广场 + 四条巷子 + 停止线。
func _city_roads(data, mats: Dictionary, fb: Dictionary) -> void:
	var S := float(data.size)
	var road := CITY_ROAD_HALF
	var walk := CITY_WALK_W
	var curb := CITY_CURB_W
	var rb := _ob("asphalt", mats, fb)
	var sb := _ob("sidewalk", mats, fb)
	var pb := _ob("plaza", mats, fb)
	var tb := _ob("trim", mats, fb)
	# 车行道：3 cm 高，脚底与路面差 3 cm，不会有台阶感。
	rb.box(Vector3(0.0, 0.0, 0.0), Vector3(road, 0.03, S), 63)
	rb.box(Vector3(S - road, 0.0, 0.0), Vector3(S, 0.03, S), 63)
	rb.box(Vector3(road, 0.0, 0.0), Vector3(S - road, 0.03, road), 63)
	rb.box(Vector3(road, 0.0, S - road), Vector3(S - road, 0.03, S), 63)
	# 人行道：10 cm，比路面高 7 cm。
	sb.box(Vector3(road, 0.0, 0.0), Vector3(road + walk, 0.10, S), 63)
	sb.box(Vector3(S - road - walk, 0.0, 0.0), Vector3(S - road, 0.10, S), 63)
	sb.box(Vector3(road + walk, 0.0, road), Vector3(S - road - walk, 0.10, road + walk), 63)
	sb.box(Vector3(road + walk, 0.0, S - road - walk), Vector3(S - road - walk, 0.10, S - road), 63)
	# 路缘石只在两个路口之间，转角留坡口。
	var a0 := road + walk
	var a1 := S - road - walk
	sb.box(Vector3(road - curb * 0.5, 0.0, a0), Vector3(road + curb * 0.5, 0.15, a1), 63)
	sb.box(Vector3(S - road - curb * 0.5, 0.0, a0), Vector3(S - road + curb * 0.5, 0.15, a1), 63)
	sb.box(Vector3(a0, 0.0, road - curb * 0.5), Vector3(a1, 0.15, road + curb * 0.5), 63)
	sb.box(Vector3(a0, 0.0, S - road - curb * 0.5), Vector3(a1, 0.15, S - road + curb * 0.5), 63)
	# 中央广场 8×8 m，比铺装高 6 cm。
	pb.box(Vector3(CITY_PLAZA_C - CITY_PLAZA_HALF, 0.0, CITY_PLAZA_C - CITY_PLAZA_HALF),
		Vector3(CITY_PLAZA_C + CITY_PLAZA_HALF, 0.06, CITY_PLAZA_C + CITY_PLAZA_HALF), 63)
	# 四条巷子从广场伸到楼线；只铺 2 cm，压不住人行道。
	var lo := road + walk
	var hi := S - road - walk
	rb.box(Vector3(CITY_PLAZA_C - CITY_PLAZA_HALF, 0.0, lo),
		Vector3(CITY_PLAZA_C + CITY_PLAZA_HALF, 0.02, CITY_PLAZA_C - CITY_PLAZA_HALF), 63)
	rb.box(Vector3(CITY_PLAZA_C - CITY_PLAZA_HALF, 0.0, CITY_PLAZA_C + CITY_PLAZA_HALF),
		Vector3(CITY_PLAZA_C + CITY_PLAZA_HALF, 0.02, hi), 63)
	rb.box(Vector3(lo, 0.0, CITY_PLAZA_C - CITY_PLAZA_HALF),
		Vector3(CITY_PLAZA_C - CITY_PLAZA_HALF, 0.02, CITY_PLAZA_C + CITY_PLAZA_HALF), 63)
	rb.box(Vector3(CITY_PLAZA_C + CITY_PLAZA_HALF, 0.0, CITY_PLAZA_C - CITY_PLAZA_HALF),
		Vector3(hi, 0.02, CITY_PLAZA_C + CITY_PLAZA_HALF), 63)
	# 四个路口的停止线：白线压在两段半幅路上，邻块拼起来是同一条。
	var stop_y0 := 0.035
	var stop_y1 := 0.045
	tb.box(Vector3(0.45, stop_y0, 4.55), Vector3(road - 0.15, stop_y1, 4.80), 4)
	tb.box(Vector3(S - road + 0.15, stop_y0, S - 4.80), Vector3(S - 0.45, stop_y1, S - 4.55), 4)
	tb.box(Vector3(4.55, stop_y0, 0.45), Vector3(4.80, stop_y1, road - 0.15), 4)
	tb.box(Vector3(S - 4.80, stop_y0, S - road + 0.15), Vector3(S - 4.55, stop_y1, S - 0.45), 4)

func _city_lamp(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var dir: Vector2 = f.get("dir", Vector2(-1.0, 0.0))
	var dir3 := Vector3(dir.x, 0.0, dir.y).normalized()
	var yaw := atan2(dir3.z, dir3.x)
	var b := _ob("metal", mats, fb)
	b.box(pos + Vector3(-0.20, 0.0, -0.20), pos + Vector3(0.20, 0.38, 0.20), 63)
	b.box(pos + Vector3(-0.070, 0.22, -0.070), pos + Vector3(0.070, 6.15, 0.070), 63)
	var arm_c := pos + Vector3(0.0, 6.08, 0.0) + dir3 * 0.62
	_add_oriented_box(b, arm_c, Vector3(1.30, 0.09, 0.11), Vector3(0.0, yaw, 0.0))
	var head := pos + Vector3(0.0, 6.08, 0.0) + dir3 * 1.15
	b.box(head + Vector3(-0.34, -0.09, -0.17), head + Vector3(0.34, 0.06, 0.17), 63)
	var g := _ob("lamp_glow", mats, fb)
	g.box(head + Vector3(-0.27, -0.125, -0.12), head + Vector3(0.27, -0.085, 0.12), 63)

func _city_tree(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var h := float(f.get("h", 3.4))
	var sv := int(f.get("seed", 0))
	var bark := _ob("bark", mats, fb)
	bark.box(pos + Vector3(-0.12, 0.0, -0.12), pos + Vector3(0.12, h * 0.72, 0.12), 63)
	var leaf := _ob("leaf", mats, fb)
	# 三团错开的树冠。夜里/阴天的街景不需要每片叶子，轮廓够就行。
	for k in range(3):
		var ox := (Grid.noise01(sv, k, 1, 0x51A1) - 0.5) * 1.5
		var oz := (Grid.noise01(sv, k, 2, 0x51A2) - 0.5) * 1.5
		var rr := 0.85 + Grid.noise01(sv, k, 3, 0x51A3) * 0.55
		var yy := h * 0.72 + float(k) * 0.52
		leaf.box(pos + Vector3(ox - rr, yy - 0.55, oz - rr),
			pos + Vector3(ox + rr, yy + 0.55, oz + rr), 63)

func _city_planter(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var w := float(f.get("w", 2.2))
	var d := float(f.get("d", 2.2))
	var h := float(f.get("h", 0.55))
	var b := _ob("plaza", mats, fb)
	b.box(pos + Vector3(-w * 0.5, 0.0, -d * 0.5), pos + Vector3(w * 0.5, h, d * 0.5), 63)
	var soil := _ob("bark", mats, fb)
	soil.box(pos + Vector3(-w * 0.42, h - 0.04, -d * 0.42),
		pos + Vector3(w * 0.42, h + 0.02, d * 0.42), 63)

func _city_bench(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var basis := Basis(Vector3.UP, yaw)
	var ax := basis.x * 0.95
	var az := basis.z * 0.26
	var metal := _ob("metal", mats, fb)
	var wood := _ob("floor", mats, fb)
	for sx in [-1.0, 1.0]:
		metal.box(pos + ax * (0.72 * sx) - az - Vector3(0, 0, 0),
			pos + ax * (0.72 * sx) + az + Vector3(0, 0.42, 0), 63)
	wood.box(pos - ax - az + Vector3(0, 0.42, 0), pos + ax + az + Vector3(0, 0.50, 0), 63)
	wood.box(pos - ax - az + Vector3(0, 0.64, 0) - basis.z * 0.22,
		pos + ax - az + Vector3(0, 0.90, 0) - basis.z * 0.22, 63)

func _city_parking(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var x0 := float(f.get("x0", 0.0))
	var z0 := float(f.get("z0", 0.0))
	var w := float(f.get("w", 8.0))
	var d := float(f.get("d", 8.0))
	var slots := int(f.get("slots", 4))
	var b := _ob("asphalt", mats, fb)
	b.box(Vector3(x0, 0.0, z0), Vector3(x0 + w, 0.02, z0 + d), 63)
	var t := _ob("trim", mats, fb)
	var gap := w / float(maxi(slots, 1))
	for i in range(slots + 1):
		var px := x0 + gap * float(i)
		t.box(Vector3(px - 0.05, 0.022, z0 + 0.5),
			Vector3(px + 0.05, 0.028, z0 + d - 0.5), 4)

func _city_barricade(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var w := float(f.get("w", 4.6))
	var basis := Basis(Vector3.UP, yaw)
	var ax := basis.x
	var az := basis.z
	var b := _ob("wall_b", mats, fb)
	var metal := _ob("metal", mats, fb)
	var wood := _ob("floor", mats, fb)
	# 三块混凝土隔离墩 + 两摞木托盘，对应原页的临时路障。
	for i in range(3):
		var cx := pos + ax * (float(i) - 1.0) * (w / 3.0)
		b.box(cx + ax * (-0.75) + az * (-0.28) + Vector3(0, 0, 0),
			cx + ax * 0.78 + az * 0.28 + Vector3(0, 0.92, 0), 63)
	for i in range(2):
		var px := pos + ax * (w * 0.33 + float(i) * 0.9) + az * 0.75
		wood.box(px - ax * 0.55 - az * 0.35, px + ax * 0.55 + az * 0.35 + Vector3(0, 0.95, 0), 63)
	metal.box(pos - ax * (w * 0.5) - az * 0.95 + Vector3(0, 0.9, 0),
		pos + ax * (w * 0.5) - az * 0.95 + Vector3(0, 1.0, 0), 63)

func _city_memorial(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var basis := Basis(Vector3.UP, yaw)
	var ax := basis.x
	var az := basis.z
	var wall := _ob("wall_b", mats, fb)
	var trim := _ob("trim", mats, fb)
	var leaf := _ob("leaf", mats, fb)
	wall.box(pos - ax * 1.35 - az * 0.12, pos + ax * 1.35 + az * 0.12 + Vector3(0, 1.55, 0), 63)
	trim.box(pos - ax * 0.62 - az * 0.14 + Vector3(0, 0.95, 0),
		pos + ax * 0.62 + az * 0.14 + Vector3(0, 1.32, 0), 63)
	for i in range(3):
		var px := pos + ax * (float(i) - 1.0) * 0.5 + az * 0.28 + Vector3(0, 0.10, 0)
		leaf.box(px - ax * 0.12 - az * 0.10, px + ax * 0.12 + az * 0.10 + Vector3(0, 0.34, 0), 63)

## 楼体：底商外壳 + 上层体量 + 窗带/幕墙 + 屋顶女儿墙。
## 可进入楼只在底层做一间 4.6 m 深的店；上层全部封死，不做完整室内。
func _city_building(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var x0 := float(f.get("x0", 0.0))
	var z0 := float(f.get("z0", 0.0))
	var w := float(f.get("w", 9.0))
	var dd := float(f.get("d", 9.0))
	var h := float(f.get("h", 12.0))
	var x1 := x0 + w
	var z1 := z0 + dd
	var face := int(f.get("face", 0))
	var open := int(f.get("open", 0)) != 0
	var style := int(f.get("style", 0))
	var floors := int(f.get("floors", 3))
	var wk := "wall_a" if style == 0 else "wall_b"
	var wb := _ob(wk, mats, fb)
	var tb := _ob("trim", mats, fb)
	var gd := _ob("glass_dark", mats, fb)
	var gl := _ob("glass_lit", mats, fb)
	var shop := _ob("glass_lit", mats, fb)
	var db := _ob("door", mats, fb)
	var rb := _ob("roof", mats, fb)
	var flb := _ob("floor", mats, fb)
	var aw := _ob("awning", mats, fb)
	var mb := _ob("metal", mats, fb)

	var gh := CITY_GROUND_H
	var span := w if face <= 1 else dd
	var dc := 0.0
	match face:
		0:
			dc = x0 + float(f.get("door_u", span * 0.5))
		1:
			dc = x0 + float(f.get("door_u", span * 0.5))
		2:
			dc = z0 + float(f.get("door_u", span * 0.5))
		_:
			dc = z0 + float(f.get("door_u", span * 0.5))
	var dh := 0.71
	var dh_top := 2.42
	var rw := float(f.get("room_w", 6.0))
	var ru0 := float(f.get("room_u0", 1.0))

	_city_ground_walls(wb, db, x0, z0, x1, z1, face, dc, dh, dh_top, open, gh)

	if open:
		_city_shop_room(wb, rb, flb, x0, z0, x1, z1, face, ru0, rw,
			float(f.get("room_d", 4.6)))
		_city_shop_front(shop, aw, tb, x0, z0, x1, z1, face, dc, dh,
			dh_top, rw, ru0, int(f.get("awning", 0)) != 0)
	else:
		_city_closed_front(gd, db, tb, x0, z0, x1, z1, face, dc, dh, dh_top)

	# 上层体量：四面墙，厚 0.30 m。底商的顶板就是上层的底。
	wb.box(Vector3(x0, gh, z0), Vector3(x1, h, z0 + 0.30), 63)
	wb.box(Vector3(x0, gh, z1 - 0.30), Vector3(x1, h, z1), 63)
	wb.box(Vector3(x0, gh, z0 + 0.30), Vector3(x0 + 0.30, h, z1 - 0.30), 63)
	wb.box(Vector3(x1 - 0.30, gh, z0 + 0.30), Vector3(x1, h, z1 - 0.30), 63)
	# 屋顶板 + 女儿墙。
	rb.box(Vector3(x0, h, z0), Vector3(x1, h + 0.22, z1), 4)
	var ph := 0.72
	tb.box(Vector3(x0, h + 0.22, z0), Vector3(x1, h + ph, z0 + 0.18), 63)
	tb.box(Vector3(x0, h + 0.22, z1 - 0.18), Vector3(x1, h + ph, z1), 63)
	tb.box(Vector3(x0, h + 0.22, z0 + 0.18), Vector3(x0 + 0.18, h + ph, z1 - 0.18), 63)
	tb.box(Vector3(x1 - 0.18, h + 0.22, z0 + 0.18), Vector3(x1, h + ph, z1 - 0.18), 63)
	# 屋顶设备：两组空调箱，高楼再补一根天线。
	var rh := h + 0.22
	mb.box(Vector3(x0 + w * 0.24, rh, z0 + dd * 0.28),
		Vector3(x0 + w * 0.24 + 1.5, rh + 0.9, z0 + dd * 0.28 + 1.1), 63)
	mb.box(Vector3(x0 + w * 0.60, rh, z0 + dd * 0.62),
		Vector3(x0 + w * 0.60 + 1.2, rh + 0.7, z0 + dd * 0.62 + 0.9), 63)
	if floors >= 10:
		var acx := x0 + w * 0.5
		var acz := z0 + dd * 0.5
		mb.box(Vector3(acx - 0.05, rh, acz - 0.05),
			Vector3(acx + 0.05, rh + 2.6, acz + 0.05), 63)

	_city_windows(f, gl, gd, tb, x0, z0, x1, z1, gh, h, style, floors)

## 底层四面墙。正面按门洞分段，其余三面实心；封闭楼正面补一扇锁死门扇。
func _city_ground_walls(wb: Geom.Builder, db: Geom.Builder,
		x0: float, z0: float, x1: float, z1: float, face: int,
		dc: float, dh: float, dtop: float, open: bool, gh: float) -> void:
	var t := 0.30
	match face:
		0:
			_city_front_x(wb, db, x0, x1, z0, z0 + t, dc, dh, dtop, open, gh)
			wb.box(Vector3(x0, 0.0, z1 - t), Vector3(x1, gh, z1), 63)
			wb.box(Vector3(x0, 0.0, z0 + t), Vector3(x0 + t, gh, z1 - t), 63)
			wb.box(Vector3(x1 - t, 0.0, z0 + t), Vector3(x1, gh, z1 - t), 63)
		1:
			_city_front_x(wb, db, x0, x1, z1 - t, z1, dc, dh, dtop, open, gh)
			wb.box(Vector3(x0, 0.0, z0), Vector3(x1, gh, z0 + t), 63)
			wb.box(Vector3(x0, 0.0, z0 + t), Vector3(x0 + t, gh, z1 - t), 63)
			wb.box(Vector3(x1 - t, 0.0, z0 + t), Vector3(x1, gh, z1 - t), 63)
		2:
			_city_front_z(wb, db, z0, z1, x0, x0 + t, dc, dh, dtop, open, gh)
			wb.box(Vector3(x0 + t, 0.0, z0), Vector3(x1, gh, z0 + t), 63)
			wb.box(Vector3(x0 + t, 0.0, z1 - t), Vector3(x1, gh, z1), 63)
			wb.box(Vector3(x1 - t, 0.0, z0 + t), Vector3(x1, gh, z1 - t), 63)
		_:
			_city_front_z(wb, db, z0, z1, x1 - t, x1, dc, dh, dtop, open, gh)
			wb.box(Vector3(x0, 0.0, z0), Vector3(x1 - t, gh, z0 + t), 63)
			wb.box(Vector3(x0, 0.0, z1 - t), Vector3(x1 - t, gh, z1), 63)
			wb.box(Vector3(x0, 0.0, z0 + t), Vector3(x0 + t, gh, z1 - t), 63)

func _city_front_x(wb: Geom.Builder, db: Geom.Builder,
		xa: float, xb: float, za: float, zb: float,
		dc: float, dh: float, dtop: float, open: bool, gh: float) -> void:
	if open:
		wb.box(Vector3(xa, 0.0, za), Vector3(dc - dh, gh, zb), 63)
		wb.box(Vector3(dc + dh, 0.0, za), Vector3(xb, gh, zb), 63)
		wb.box(Vector3(dc - dh, dtop, za), Vector3(dc + dh, gh, zb), 63)
	else:
		wb.box(Vector3(xa, 0.0, za), Vector3(xb, gh, zb), 63)
		db.box(Vector3(dc - dh, 0.08, za - 0.03),
			Vector3(dc + dh, dtop, za + 0.03), 63)

func _city_front_z(wb: Geom.Builder, db: Geom.Builder,
		za: float, zb: float, xa: float, xb: float,
		dc: float, dh: float, dtop: float, open: bool, gh: float) -> void:
	if open:
		wb.box(Vector3(xa, 0.0, za), Vector3(xb, gh, dc - dh), 63)
		wb.box(Vector3(xa, 0.0, dc + dh), Vector3(xb, gh, zb), 63)
		wb.box(Vector3(xa, dtop, dc - dh), Vector3(xb, gh, dc + dh), 63)
	else:
		wb.box(Vector3(xa, 0.0, za), Vector3(xb, gh, zb), 63)
		db.box(Vector3(xa - 0.03, 0.08, dc - dh),
			Vector3(xa + 0.03, dtop, dc + dh), 63)

## 底商内间：三面隔墙 + 地板 + 顶板。第四面就是带门洞的正面墙。
func _city_shop_room(wb: Geom.Builder, rb: Geom.Builder, flb: Geom.Builder,
		x0: float, z0: float, x1: float, z1: float, face: int,
		u0: float, rw: float, rd: float) -> void:
	var t := 0.16
	var top := 2.94
	match face:
		0:
			var a := x0 + u0
			var b := a + rw
			wb.box(Vector3(a - t, 0.0, z0), Vector3(a, top, z0 + rd), 63)
			wb.box(Vector3(b, 0.0, z0), Vector3(b + t, top, z0 + rd), 63)
			wb.box(Vector3(a, 0.0, z0 + rd - t), Vector3(b, top, z0 + rd), 63)
			flb.box(Vector3(a, 0.0, z0), Vector3(b, 0.12, z0 + rd), 63)
			rb.box(Vector3(a, 2.82, z0), Vector3(b, 2.96, z0 + rd), 63)
		1:
			var a2 := x0 + u0
			var b2 := a2 + rw
			wb.box(Vector3(a2 - t, 0.0, z1 - rd), Vector3(a2, top, z1), 63)
			wb.box(Vector3(b2, 0.0, z1 - rd), Vector3(b2 + t, top, z1), 63)
			wb.box(Vector3(a2, 0.0, z1 - rd), Vector3(b2, top, z1 - rd + t), 63)
			flb.box(Vector3(a2, 0.0, z1 - rd), Vector3(b2, 0.12, z1), 63)
			rb.box(Vector3(a2, 2.82, z1 - rd), Vector3(b2, 2.96, z1), 63)
		2:
			var a3 := z0 + u0
			var b3 := a3 + rw
			wb.box(Vector3(x0, 0.0, a3 - t), Vector3(x0 + rd, top, a3), 63)
			wb.box(Vector3(x0, 0.0, b3), Vector3(x0 + rd, top, b3 + t), 63)
			wb.box(Vector3(x0 + rd - t, 0.0, a3), Vector3(x0 + rd, top, b3), 63)
			flb.box(Vector3(x0, 0.0, a3), Vector3(x0 + rd, 0.12, b3), 63)
			rb.box(Vector3(x0, 2.82, a3), Vector3(x0 + rd, 2.96, b3), 63)
		_:
			var a4 := z0 + u0
			var b4 := a4 + rw
			wb.box(Vector3(x1 - rd, 0.0, a4 - t), Vector3(x1, top, a4), 63)
			wb.box(Vector3(x1 - rd, 0.0, b4), Vector3(x1, top, b4 + t), 63)
			wb.box(Vector3(x1 - rd, 0.0, a4), Vector3(x1 - rd + t, top, b4), 63)
			flb.box(Vector3(x1 - rd, 0.0, a4), Vector3(x1, 0.12, b4), 63)
			rb.box(Vector3(x1 - rd, 2.82, a4), Vector3(x1, 2.96, b4), 63)

## 底商正面：门框、橱窗、雨棚。橱窗是贴在墙上的发光/暗色面板，
## 原页说大多数窗只是暗色镜面，看不见室内。
func _city_shop_front(shop: Geom.Builder, aw: Geom.Builder, tb: Geom.Builder,
		x0: float, z0: float, x1: float, z1: float, face: int,
		dc: float, dh: float, dtop: float, rw: float, u0: float,
		has_awning: bool) -> void:
	var y0 := 0.55
	var y1 := 2.32
	var px := 0.035
	var a := 0.0
	var b := 0.0
	match face:
		0:
			a = x0 + u0 + 0.12
			b = a + rw - 0.24
			_city_panel(shop, Vector3(a, y0, z0 - px), Vector3(dc - dh - 0.12, y1, z0 + px), 0)
			_city_panel(shop, Vector3(dc + dh + 0.12, y0, z0 - px), Vector3(b, y1, z0 + px), 0)
			tb.box(Vector3(dc - dh - 0.08, 0.10, z0 - 0.06),
				Vector3(dc - dh, dtop + 0.10, z0 + 0.06), 63)
			tb.box(Vector3(dc + dh, 0.10, z0 - 0.06),
				Vector3(dc + dh + 0.08, dtop + 0.10, z0 + 0.06), 63)
			tb.box(Vector3(dc - dh - 0.08, dtop, z0 - 0.06),
				Vector3(dc + dh + 0.08, dtop + 0.10, z0 + 0.06), 63)
			tb.box(Vector3(a - 0.10, 2.42, z0 - 0.18), Vector3(b + 0.10, 2.56, z0 + 0.06), 63)
			if has_awning:
				aw.box(Vector3(a - 0.20, 2.62, z0 - 1.05),
					Vector3(b + 0.20, 2.80, z0), 63)
		1:
			a = x0 + u0 + 0.12
			b = a + rw - 0.24
			_city_panel(shop, Vector3(a, y0, z1 - px), Vector3(dc - dh - 0.12, y1, z1 + px), 1)
			_city_panel(shop, Vector3(dc + dh + 0.12, y0, z1 - px), Vector3(b, y1, z1 + px), 1)
			tb.box(Vector3(dc - dh - 0.08, 0.10, z1 - 0.06),
				Vector3(dc - dh, dtop + 0.10, z1 + 0.06), 63)
			tb.box(Vector3(dc + dh, 0.10, z1 - 0.06),
				Vector3(dc + dh + 0.08, dtop + 0.10, z1 + 0.06), 63)
			tb.box(Vector3(dc - dh - 0.08, dtop, z1 - 0.06),
				Vector3(dc + dh + 0.08, dtop + 0.10, z1 + 0.06), 63)
			tb.box(Vector3(a - 0.10, 2.42, z1 - 0.06), Vector3(b + 0.10, 2.56, z1 + 0.18), 63)
			if has_awning:
				aw.box(Vector3(a - 0.20, 2.62, z1), Vector3(b + 0.20, 2.80, z1 + 1.05), 63)
		2:
			a = z0 + u0 + 0.12
			b = a + rw - 0.24
			_city_panel(shop, Vector3(x0 - px, y0, a), Vector3(x0 + px, y1, dc - dh - 0.12), 2)
			_city_panel(shop, Vector3(x0 - px, y0, dc + dh + 0.12), Vector3(x0 + px, y1, b), 2)
			tb.box(Vector3(x0 - 0.06, 0.10, dc - dh - 0.08),
				Vector3(x0 + 0.06, dtop + 0.10, dc - dh), 63)
			tb.box(Vector3(x0 - 0.06, 0.10, dc + dh),
				Vector3(x0 + 0.06, dtop + 0.10, dc + dh + 0.08), 63)
			tb.box(Vector3(x0 - 0.06, dtop, dc - dh - 0.08),
				Vector3(x0 + 0.06, dtop + 0.10, dc + dh + 0.08), 63)
			tb.box(Vector3(x0 - 0.18, 2.42, a - 0.10), Vector3(x0 + 0.06, 2.56, b + 0.10), 63)
			if has_awning:
				aw.box(Vector3(x0 - 1.05, 2.62, a - 0.20),
					Vector3(x0, 2.80, b + 0.20), 63)
		_:
			a = z0 + u0 + 0.12
			b = a + rw - 0.24
			_city_panel(shop, Vector3(x1 - px, y0, a), Vector3(x1 + px, y1, dc - dh - 0.12), 3)
			_city_panel(shop, Vector3(x1 - px, y0, dc + dh + 0.12), Vector3(x1 + px, y1, b), 3)
			tb.box(Vector3(x1 - 0.06, 0.10, dc - dh - 0.08),
				Vector3(x1 + 0.06, dtop + 0.10, dc - dh), 63)
			tb.box(Vector3(x1 - 0.06, 0.10, dc + dh),
				Vector3(x1 + 0.06, dtop + 0.10, dc + dh + 0.08), 63)
			tb.box(Vector3(x1 - 0.06, dtop, dc - dh - 0.08),
				Vector3(x1 + 0.06, dtop + 0.10, dc + dh + 0.08), 63)
			tb.box(Vector3(x1 - 0.06, 2.42, a - 0.10), Vector3(x1 + 0.18, 2.56, b + 0.10), 63)
			if has_awning:
				aw.box(Vector3(x1, 2.62, a - 0.20), Vector3(x1 + 1.05, 2.80, b + 0.20), 63)

func _city_closed_front(gd: Geom.Builder, db: Geom.Builder, tb: Geom.Builder,
		x0: float, z0: float, x1: float, z1: float, face: int,
		dc: float, dh: float, dtop: float) -> void:
	var y0 := 0.78
	var y1 := 2.30
	var px := 0.035
	match face:
		0:
			_city_panel(gd, Vector3(x0 + 0.40, y0, z0 - px), Vector3(dc - dh - 0.10, y1, z0 + px), 0)
			_city_panel(gd, Vector3(dc + dh + 0.10, y0, z0 - px), Vector3(x1 - 0.40, y1, z0 + px), 0)
			tb.box(Vector3(dc - dh - 0.08, 0.10, z0 - 0.06),
				Vector3(dc + dh + 0.08, dtop + 0.10, z0 + 0.06), 63)
		1:
			_city_panel(gd, Vector3(x0 + 0.40, y0, z1 - px), Vector3(dc - dh - 0.10, y1, z1 + px), 1)
			_city_panel(gd, Vector3(dc + dh + 0.10, y0, z1 - px), Vector3(x1 - 0.40, y1, z1 + px), 1)
			tb.box(Vector3(dc - dh - 0.08, 0.10, z1 - 0.06),
				Vector3(dc + dh + 0.08, dtop + 0.10, z1 + 0.06), 63)
		2:
			_city_panel(gd, Vector3(x0 - px, y0, z0 + 0.40), Vector3(x0 + px, y1, dc - dh - 0.10), 2)
			_city_panel(gd, Vector3(x0 - px, y0, dc + dh + 0.10), Vector3(x0 + px, y1, z1 - 0.40), 2)
			tb.box(Vector3(x0 - 0.06, 0.10, dc - dh - 0.08),
				Vector3(x0 + 0.06, dtop + 0.10, dc + dh + 0.08), 63)
		_:
			_city_panel(gd, Vector3(x1 - px, y0, z0 + 0.40), Vector3(x1 + px, y1, dc - dh - 0.10), 3)
			_city_panel(gd, Vector3(x1 - px, y0, dc + dh + 0.10), Vector3(x1 + px, y1, z1 - 0.40), 3)
			tb.box(Vector3(x1 - 0.06, 0.10, dc - dh - 0.08),
				Vector3(x1 + 0.06, dtop + 0.10, dc + dh + 0.08), 63)

## 贴墙玻璃板：只建外表面与上下沿。背面埋在墙体里，两端 5 cm 的侧面在正常
## 街面视角看不到。一个窗带盒子从 36 个顶点降到 18 个，L11 每块少约 2000 顶点。
## axis：0 = 朝 -Z，1 = 朝 +Z，2 = 朝 -X，3 = 朝 +X。
func _city_panel(b: Geom.Builder, minb: Vector3, maxb: Vector3, axis: int) -> void:
	var faces := 4 | 8
	match axis:
		0:
			faces |= 32
		1:
			faces |= 16
		2:
			faces |= 2
		_:
			faces |= 1
	b.box(minb, maxb, faces)

## 上层窗：0 = 水平窗带，1 = 三连方窗，2 = 整面幕墙（高楼）。
func _city_windows(f: Dictionary, gl: Geom.Builder, gd: Geom.Builder,
		tb: Geom.Builder,
		x0: float, z0: float, x1: float, z1: float,
		gh: float, h: float, style: int, floors: int) -> void:
	var lit := int(f.get("lit", 0)) != 0
	var sv := int(f.get("seed", 0))
	var inset := 0.55
	# 高层不做三连方窗：一层 12 个窗洞 × 16 层会把每块的盒子数翻倍。
	# 高层统一退回水平窗带或幕墙，低层保留方窗的细节。
	var style_eff := style
	if style == 1 and floors > 6:
		style_eff = 0
	var curtain := style_eff == 2 and floors >= 6
	if curtain:
		var yy0 := gh + 0.55
		var yy1 := h - 0.40
		_city_panel(gd, Vector3(x0 + inset, yy0, z0 - 0.035), Vector3(x1 - inset, yy1, z0 + 0.015), 0)
		_city_panel(gd, Vector3(x0 + inset, yy0, z1 - 0.015), Vector3(x1 - inset, yy1, z1 + 0.035), 1)
		_city_panel(gd, Vector3(x0 - 0.035, yy0, z0 + inset), Vector3(x0 + 0.015, yy1, z1 - inset), 2)
		_city_panel(gd, Vector3(x1 - 0.015, yy0, z0 + inset), Vector3(x1 + 0.035, yy1, z1 - inset), 3)
		# 每两层一道横挺；16 层从 60 个盒子降到 32 个。
		var step_fl := 2 if floors > 8 else 1
		for fl in range(1, floors, step_fl):
			var y := gh + float(fl) * CITY_FLOOR_H - 0.04
			tb.box(Vector3(x0 - 0.05, y, z0 - 0.06), Vector3(x1 + 0.05, y + 0.08, z0 + 0.02), 63)
			tb.box(Vector3(x0 - 0.05, y, z1 - 0.02), Vector3(x1 + 0.05, y + 0.08, z1 + 0.06), 63)
			tb.box(Vector3(x0 - 0.06, y, z0 + 0.02), Vector3(x0 + 0.02, y + 0.08, z1 - 0.02), 63)
			tb.box(Vector3(x1 - 0.02, y, z0 + 0.02), Vector3(x1 + 0.06, y + 0.08, z1 - 0.02), 63)
	else:
		for fl in range(1, floors):
			var wy := gh + float(fl - 1) * CITY_FLOOR_H + 0.92
			var wy1 := wy + 1.34
			var use_lit := lit and ((sv + fl) % 3) == 0
			var b: Geom.Builder = gl if use_lit else gd
			if style_eff == 1:
				# 三连方窗：每面切成三块，保留竖向墙垛。
				for face_i in range(4):
					var lo := inset
					var hi := (x1 - x0 if face_i <= 1 else z1 - z0) - inset
					var step := (hi - lo) / 3.0
					for k in range(3):
						var a := lo + step * float(k) + 0.16
						var c := lo + step * float(k + 1) - 0.16
						if face_i == 0:
							_city_panel(b, Vector3(x0 + a, wy, z0 - 0.035), Vector3(x0 + c, wy1, z0 + 0.015), 0)
						elif face_i == 1:
							_city_panel(b, Vector3(x0 + a, wy, z1 - 0.015), Vector3(x0 + c, wy1, z1 + 0.035), 1)
						elif face_i == 2:
							_city_panel(b, Vector3(x0 - 0.035, wy, z0 + a), Vector3(x0 + 0.015, wy1, z0 + c), 2)
						else:
							_city_panel(b, Vector3(x1 - 0.015, wy, z0 + a), Vector3(x1 + 0.035, wy1, z0 + c), 3)
			else:
				_city_panel(b, Vector3(x0 + inset, wy, z0 - 0.035), Vector3(x1 - inset, wy1, z0 + 0.015), 0)
				_city_panel(b, Vector3(x0 + inset, wy, z1 - 0.015), Vector3(x1 - inset, wy1, z1 + 0.035), 1)
				_city_panel(b, Vector3(x0 - 0.035, wy, z0 + inset), Vector3(x0 + 0.015, wy1, z1 - inset), 2)
				_city_panel(b, Vector3(x1 - 0.015, wy, z0 + inset), Vector3(x1 + 0.035, wy1, z1 - inset), 3)
	# 竖向墙垛：每面两根，压住窗带接缝，也让 bland 的楼体有一点节奏。
	for k in [1, 3]:
		var t := float(k) / 4.0
		var px := x0 + (x1 - x0) * t
		var pz := z0 + (z1 - z0) * t
		tb.box(Vector3(px - 0.05, gh, z0 - 0.10), Vector3(px + 0.05, h - 0.25, z0 + 0.01), 63)
		tb.box(Vector3(px - 0.05, gh, z1 - 0.01), Vector3(px + 0.05, h - 0.25, z1 + 0.10), 63)
		tb.box(Vector3(x0 - 0.10, gh, pz - 0.05), Vector3(x0 + 0.01, h - 0.25, pz + 0.05), 63)
		tb.box(Vector3(x1 - 0.01, gh, pz - 0.05), Vector3(x1 + 0.10, h - 0.25, pz + 0.05), 63)

## 灯杆、树干、长椅、花池、路障的简化碰撞盒。楼体已在凹多边形里。
func _city_feature_bodies(data, body: StaticBody3D) -> void:
	for f in data.features:
		match str(f.get("type", "")):
			"streetlamp":
				var p: Vector3 = f.get("pos", Vector3.ZERO)
				_add_box_shape(body, p + Vector3(-0.12, 0.0, -0.12), p + Vector3(0.12, 6.0, 0.12))
			"tree":
				var tp: Vector3 = f.get("pos", Vector3.ZERO)
				var th := float(f.get("h", 3.4))
				_add_box_shape(body, tp + Vector3(-0.14, 0.0, -0.14),
					tp + Vector3(0.14, th * 0.75, 0.14))
			"planter":
				var pp: Vector3 = f.get("pos", Vector3.ZERO)
				var pw := float(f.get("w", 2.2)) * 0.5
				var pd := float(f.get("d", 2.2)) * 0.5
				_add_box_shape(body, pp + Vector3(-pw, 0.0, -pd),
					pp + Vector3(pw, float(f.get("h", 0.55)), pd))
			"bench":
				var bp: Vector3 = f.get("pos", Vector3.ZERO)
				_add_box_shape(body, bp + Vector3(-0.95, 0.0, -0.30),
					bp + Vector3(0.95, 0.52, 0.30))
			"barricade":
				var kp: Vector3 = f.get("pos", Vector3.ZERO)
				var kw := float(f.get("w", 4.6)) * 0.5
				_add_box_shape(body, kp + Vector3(-kw, 0.0, -0.5),
					kp + Vector3(kw, 1.0, 0.5))

# =====================================================================================
# L9 郊区：街道板 + 可进入的住宅 + 前后院（旧路径）
# =====================================================================================

## 四条边的半幅路面 + 人行道 + 路缘石。东/西向铺满整块，
## 南/北向只铺到人行道内侧，避免四个路口叠面。
func _sub_roads(data, mats: Dictionary, fb: Dictionary) -> void:
	var S := float(data.size)
	var road := 3.5
	var walk := 1.6
	var curb := 0.16
	var rb := _ob("asphalt", mats, fb)
	var wb := _ob("sidewalk", mats, fb)
	# 车行道：总高 3 cm，玩家脚底与路面差 3 cm，不会形成台阶感。
	rb.box(Vector3(0.0, 0.0, 0.0), Vector3(road, 0.03, S), 63)
	rb.box(Vector3(S - road, 0.0, 0.0), Vector3(S, 0.03, S), 63)
	rb.box(Vector3(road, 0.0, 0.0), Vector3(S - road, 0.03, road), 63)
	rb.box(Vector3(road, 0.0, S - road), Vector3(S - road, 0.03, S), 63)
	# 人行道：7 cm，比路面高 4 cm。路缘石与人行道共用材质，少一个批次。
	wb.box(Vector3(road, 0.0, 0.0), Vector3(road + walk, 0.07, S), 63)
	wb.box(Vector3(S - road - walk, 0.0, 0.0), Vector3(S - road, 0.07, S), 63)
	wb.box(Vector3(road + walk, 0.0, road), Vector3(S - road - walk, 0.07, road + walk), 63)
	wb.box(Vector3(road + walk, 0.0, S - road - walk), Vector3(S - road - walk, 0.07, S - road), 63)
	# 路缘只在两个路口之间，转角留出坡口。
	var a0 := road + walk
	var a1 := S - road - walk
	wb.box(Vector3(road - curb * 0.5, 0.0, a0), Vector3(road + curb * 0.5, 0.12, a1), 63)
	wb.box(Vector3(S - road - curb * 0.5, 0.0, a0), Vector3(S - road + curb * 0.5, 0.12, a1), 63)
	wb.box(Vector3(a0, 0.0, road - curb * 0.5), Vector3(a1, 0.12, road + curb * 0.5), 63)
	wb.box(Vector3(a0, 0.0, S - road - curb * 0.5), Vector3(a1, 0.12, S - road + curb * 0.5), 63)

func _sub_features(holder: Node3D, data, mats: Dictionary, fb: Dictionary,
		body: StaticBody3D) -> void:
	for f in data.features:
		var t := str(f.get("type", ""))
		match t:
			"streetlamp":
				_sub_lamp(f, mats, fb)
			"house":
				_sub_house(f, mats, fb)
			"fence":
				_sub_fence(f, mats, fb, body)
			"driveway":
				_sub_slab(f, mats, fb, "sidewalk", float(f.get("w", 2.6)), 0.075)
			"walk_path":
				_sub_slab(f, mats, fb, "sidewalk", float(f.get("w", 1.0)), 0.085)
			"puddle":
				_sub_puddle(f, mats, fb)
			"leaves":
				_sub_leaves(f, mats, fb)
			"dead_tree":
				_sub_dead_tree(f, mats, fb)
			"yard_deco":
				_sub_yard_deco(f, mats, fb)
			"playground":
				_sub_playground(f, mats, fb)
			"powerline":
				_sub_powerline(f, mats, fb)
			"airport_sign":
				_sub_airport_sign(holder, f, mats, fb)
			"arrow_sign":
				_sub_sign(holder, f, "沿箭头走  →  L11", "FOLLOW THE ARROW  →  L11", 2.35)
			"playground_sign":
				_sub_sign(holder, f, "游乐场的管道", "Playground tubes", 1.85)
			"powerline_sign":
				_sub_sign(holder, f, "电线杆", "Power lines", 1.70)

func _sub_sign(holder: Node3D, f: Dictionary, zh: String, en: String, h: float) -> void:
	var s = PropsScript.sign(zh, en, h)
	if s == null:
		return
	s.position = f.get("pos", Vector3.ZERO)
	s.rotation.y = float(f.get("yaw", 0.0))
	holder.add_child(s)

func _sub_slab(f: Dictionary, mats: Dictionary, fb: Dictionary,
		key: String, w: float, top: float) -> void:
	var b := _ob(key, mats, fb)
	var x := float(f.get("x", 0.0))
	var z0 := float(f.get("z0", 0.0))
	var z1 := float(f.get("z1", 0.0))
	b.box(Vector3(x - w * 0.5, 0.0, minf(z0, z1)),
		Vector3(x + w * 0.5, top, maxf(z0, z1)), 63)

func _sub_lamp(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var dir: Vector2 = f.get("dir", Vector2(-1.0, -1.0))
	var dir3 := Vector3(dir.x, 0.0, dir.y).normalized()
	var yaw := atan2(dir3.z, dir3.x)
	var b := _ob("metal", mats, fb)
	b.box(pos + Vector3(-0.16, 0.0, -0.16), pos + Vector3(0.16, 0.34, 0.16), 63)
	b.box(pos + Vector3(-0.065, 0.20, -0.065), pos + Vector3(0.065, 5.10, 0.065), 63)
	var arm_c := pos + Vector3(0.0, 5.02, 0.0) + dir3 * 0.58
	_add_oriented_box(b, arm_c, Vector3(1.18, 0.09, 0.11), Vector3(0.0, yaw, 0.0))
	var head := pos + Vector3(0.0, 5.00, 0.0) + dir3 * 1.14
	b.box(head + Vector3(-0.30, -0.05, -0.16), head + Vector3(0.30, 0.06, 0.16), 63)
	if int(f.get("lit", 0)) != 0:
		var g := _ob("lamp_glow", mats, fb)
		g.box(head + Vector3(-0.24, -0.085, -0.11), head + Vector3(0.24, -0.045, 0.11), 63)

func _sub_puddle(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var r := float(f.get("r", 0.7))
	_add_disk(_ob("puddle", mats, fb), pos, r, 12)

func _sub_fence(f: Dictionary, mats: Dictionary, fb: Dictionary, body: StaticBody3D) -> void:
	var x0 := float(f.get("x0", 0.0))
	var x1 := float(f.get("x1", 0.0))
	var z := float(f.get("z", 0.0))
	if x1 - x0 < 0.7:
		return
	var b := _ob("wood", mats, fb)
	# 两道横梁 + 立柱 + 顶压条。竖板条省掉：夜里只看得见轮廓，
	# 却要为每块多出两百多个盒子和一万个顶点。
	b.box(Vector3(x0, 0.34, z - 0.035), Vector3(x1, 0.40, z + 0.035), 63)
	b.box(Vector3(x0, 0.76, z - 0.035), Vector3(x1, 0.82, z + 0.035), 63)
	var n := maxi(2, int((x1 - x0) / 1.90) + 1)
	for i in range(n):
		var px := lerpf(x0, x1, float(i) / float(n - 1))
		b.box(Vector3(px - 0.065, 0.0, z - 0.065), Vector3(px + 0.065, 1.06, z + 0.065), 63)
	b.box(Vector3(x0, 0.98, z - 0.045), Vector3(x1, 1.04, z + 0.045), 63)
	# 围栏碰撞用一个整段盒子，比把横梁三角面塞进凹多边形便宜得多。
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(x1 - x0, 1.06, 0.14)
	cs.shape = sh
	cs.position = Vector3((x0 + x1) * 0.5, 0.53, z)
	body.add_child(cs)

func _sub_leaves(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var sv := int(f.get("seed", 0))
	var b := _ob("leaves", mats, fb)
	for k in range(3):
		var ox := (Grid.noise01(sv, k, 1, 0x9E11) - 0.5) * 1.5
		var oz := (Grid.noise01(sv, k, 2, 0x9E12) - 0.5) * 1.5
		_add_oriented_box(b, pos + Vector3(ox, 0.004 + float(k) * 0.003, oz),
			Vector3(0.16 + Grid.noise01(sv, k, 3, 0x9E13) * 0.14, 0.012,
				0.22 + Grid.noise01(sv, k, 4, 0x9E14) * 0.18),
			Vector3(0.0, Grid.noise01(sv, k, 5, 0x9E15) * TAU, 0.0))

func _sub_dead_tree(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var h := float(f.get("h", 3.2))
	var sv := int(f.get("seed", 0))
	var b := _ob("bark", mats, fb)
	var lean := Vector3(
		(Grid.noise01(sv, 0, 1, 0xA101) - 0.5) * 0.22,
		0.0,
		(Grid.noise01(sv, 0, 2, 0xA102) - 0.5) * 0.22)
	var th := h * 0.62
	_add_oriented_box(b, pos + Vector3(0.0, th * 0.5, 0.0),
		Vector3(0.20, th, 0.20), lean)
	for k in range(3):
		var ang := TAU * float(k) / 3.0 + Grid.noise01(sv, k, 3, 0xA103) * 1.1
		var base := pos + Vector3(0.0, th * (0.55 + 0.12 * float(k)), 0.0)
		var tip := base + Vector3(cos(ang) * h * 0.30, h * (0.24 + 0.06 * float(k)),
			sin(ang) * h * 0.30)
		_add_oriented_box(b, (base + tip) * 0.5,
			Vector3(0.075, base.distance_to(tip), 0.075),
			Vector3(sin(ang) * 0.35, ang, -cos(ang) * 0.35))

func _sub_yard_deco(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var kind := int(f.get("kind", 0))
	var b := _ob("wood", mats, fb)
	if kind == 0:
		_add_oriented_box(b, pos + Vector3(0.0, 0.74, 0.0),
			Vector3(1.70, 0.09, 0.86), Vector3(0.0, yaw, 0.0))
		for sx in [-0.62, 0.62]:
			for sz in [-0.32, 0.32]:
				var leg := pos + Vector3(sx, 0.36, sz)
				_add_oriented_box(b, leg, Vector3(0.09, 0.72, 0.09), Vector3(0.0, yaw, 0.0))
		for sx in [-0.98, 0.98]:
			_add_oriented_box(b, pos + Vector3(sx, 0.45, 0.0),
				Vector3(0.38, 0.07, 0.84), Vector3(0.0, yaw, 0.0))
	else:
		_add_oriented_box(b, pos + Vector3(0.0, 0.44, 0.0),
			Vector3(1.60, 0.08, 0.46), Vector3(0.0, yaw, 0.0))
		_add_oriented_box(b, pos + Vector3(0.0, 0.76, 0.21),
			Vector3(1.60, 0.42, 0.07), Vector3(-0.12, yaw, 0.0))
		for sx in [-0.62, 0.62]:
			_add_oriented_box(b, pos + Vector3(sx, 0.22, 0.0),
				Vector3(0.08, 0.44, 0.40), Vector3(0.0, yaw, 0.0))

func _sub_playground(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var metal := _ob("metal", mats, fb)
	var wood := _ob("wood", mats, fb)
	# 秋千架：两根 A 字腿 + 横梁 + 两副秋千。
	for side in [-1.9, 1.9]:
		var base := pos + Vector3(side, 0.0, 0.0)
		_add_oriented_box(metal, base + Vector3(0.0, 1.22, 0.0),
			Vector3(0.10, 2.44, 0.10), Vector3(0.0, yaw, 0.0))
		_add_oriented_box(metal, base + Vector3(0.0, 1.20, 0.0),
			Vector3(0.09, 2.40, 0.09), Vector3(0.38, yaw, 0.0))
	_add_oriented_box(metal, pos + Vector3(0.0, 2.44, 0.0),
		Vector3(4.00, 0.10, 0.10), Vector3(0.0, yaw, 0.0))
	for sx in [-0.9, 0.9]:
		for cz in [-0.22, 0.22]:
			_add_oriented_box(metal, pos + Vector3(sx + cz, 1.72, 0.0),
				Vector3(0.025, 1.42, 0.025), Vector3(0.0, yaw, 0.0))
		_add_oriented_box(wood, pos + Vector3(sx, 0.98, 0.0),
			Vector3(0.42, 0.06, 0.20), Vector3(0.0, yaw, 0.0))
	# 滑梯：平台、爬梯、斜板。
	_add_oriented_box(metal, pos + Vector3(3.0, 1.35, 0.0),
		Vector3(1.20, 0.10, 1.20), Vector3(0.0, yaw, 0.0))
	for lx in [2.55, 3.45]:
		for lz in [-0.5, 0.5]:
			_add_oriented_box(metal, pos + Vector3(lx, 0.68, lz),
				Vector3(0.08, 1.36, 0.08), Vector3(0.0, yaw, 0.0))
	_add_oriented_box(metal, pos + Vector3(3.0, 0.62, -0.9),
		Vector3(0.72, 0.07, 2.10), Vector3(0.62, yaw, 0.0))
	for k in range(4):
		_add_oriented_box(metal, pos + Vector3(3.0, 0.18 + float(k) * 0.30, 0.05),
			Vector3(0.70, 0.05, 0.05), Vector3(0.0, yaw, 0.0))
	# 原页提到的游乐管道：六块板围出一段可钻的短管。
	var tube_c := pos + Vector3(-3.1, 0.98, 1.2)
	for k in range(6):
		var ang := TAU * float(k) / 6.0
		var off := Vector3(cos(ang), sin(ang), 0.0) * 0.86
		_add_oriented_box(metal, tube_c + off,
			Vector3(0.08, 0.52, 2.60), Vector3(0.0, yaw, ang + PI * 0.5))

func _sub_powerline(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var z0 := float(f.get("z0", 6.0))
	var z1 := float(f.get("z1", 35.0))
	var metal := _ob("metal", mats, fb)
	var wood := _ob("bark", mats, fb)
	var n := 3
	for i in range(n):
		var z := lerpf(z0, z1, float(i) / float(n - 1))
		_add_oriented_box(wood, Vector3(pos.x, 2.9, z),
			Vector3(0.22, 5.8, 0.22), Vector3.ZERO)
		_add_oriented_box(wood, Vector3(pos.x, 5.25, z),
			Vector3(1.90, 0.14, 0.14), Vector3.ZERO)
		for dx in [-0.78, 0.0, 0.78]:
			_add_oriented_box(metal, Vector3(pos.x + dx, 5.38, z),
				Vector3(0.08, 0.18, 0.08), Vector3.ZERO)
	for dx in [-0.78, 0.0, 0.78]:
		_add_oriented_box(metal, Vector3(pos.x + dx, 5.32, (z0 + z1) * 0.5),
			Vector3(0.035, 0.035, z1 - z0), Vector3.ZERO)

func _sub_airport_sign(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var metal := _ob("metal", mats, fb)
	var wood := _ob("wood", mats, fb)
	for dx in [-1.25, 1.25]:
		_add_oriented_box(metal, pos + Vector3(dx, 1.55, 0.0),
			Vector3(0.12, 3.10, 0.12), Vector3(0.0, yaw, 0.0))
	_add_oriented_box(wood, pos + Vector3(0.0, 2.45, 0.0),
		Vector3(3.30, 1.15, 0.10), Vector3(0.0, yaw, 0.0))
	var lbl := PropsScript.make_label3d("AIRPORT  →", 56, Color(0.86, 0.90, 0.72))
	lbl.position = pos + Vector3(0.0, 2.48, -0.09)
	lbl.rotation.y = yaw + PI
	holder.add_child(lbl)

## 房子的全部几何。内部按 cut_x / cut_z 分成 2~3 个房间，
## 每个隔墙留 1 m 门洞；门洞上方补门楣，从街上能看出这是门。
func _sub_house(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var w := float(f.get("w", 8.0))
	var d := float(f.get("d", 6.4))
	var H := float(f.get("h", 2.7))
	var x0 := pos.x
	var z0 := pos.z
	var x1 := x0 + w
	var z1 := z0 + d
	var T := 0.16
	var front := int(f.get("front", 0))
	var style := int(f.get("style", 0))
	var garage := int(f.get("garage", 0)) != 0
	var lit := int(f.get("lit", 0)) != 0 and int(f.get("empty", 0)) == 0
	var main_u := 3.0 if garage else 0.0
	var door_u := float(f.get("door_u", main_u + w * 0.4))
	var door_x := x0 + door_u
	var cut_x := x0 + float(f.get("cut_x", w * 0.55))
	var cut_z := -1.0
	var cut_z_local := float(f.get("cut_z", -1.0))
	if cut_z_local > 0.0:
		cut_z = z0 + cut_z_local
	var door_z := z0 + float(f.get("door_z", d * 0.5))
	var door_x2 := x0 + float(f.get("door_x", main_u + w * 0.4))

	var wall := _ob("wall", mats, fb)
	var trim := _ob("trim", mats, fb)
	var roof := _ob("roof", mats, fb)
	var floor_b := _ob("floor", mats, fb)
	var wood := _ob("wood", mats, fb)
	var metal := _ob("metal", mats, fb)
	var door_b := _ob("door", mats, fb)
	var furn := _ob("furn", mats, fb)

	# 地板与吊顶。吊顶只留下表面，免得从屋顶看进去是一块实心板。
	floor_b.box(Vector3(x0 + 0.02, 0.02, z0 + 0.02), Vector3(x1 - 0.02, 0.06, z1 - 0.02), 4)
	trim.box(Vector3(x0 + T, H - 0.06, z0 + T), Vector3(x1 - T, H, z1 - T), 8)

	# 四面外墙。前墙按 door_u 留 1.1 m 门洞，其余实心。
	var front_z0 := z0
	var front_z1 := z0 + T
	var back_z0 := z1 - T
	var back_z1 := z1
	if front == 0:
		_sub_wall_z(wall, front_z0, front_z1, x0 + T, x1 - T, H,
			[[door_x - 0.55, door_x + 0.55]])
		_sub_wall_z(wall, back_z0, back_z1, x0 + T, x1 - T, H, [])
	else:
		_sub_wall_z(wall, front_z0, front_z1, x0 + T, x1 - T, H, [])
		_sub_wall_z(wall, back_z0, back_z1, x0 + T, x1 - T, H,
			[[door_x - 0.55, door_x + 0.55]])
	_sub_wall_x(wall, x0, x0 + T, z0 + T, z1 - T, H, [])
	_sub_wall_x(wall, x1 - T, x1, z0 + T, z1 - T, H, [])
	# 四个转角柱。前后墙只铺到内墙面，转角会留一个 16 cm 的缺口；
	# 玩家胶囊挤不过去，但视觉上会看到一条通到屋里的缝。
	for cx in [x0, x1 - T]:
		for cz in [z0, z1 - T]:
			wall.box(Vector3(cx, 0.0, cz), Vector3(cx + T, H, cz + T), SIDE_FACES)

	# 室内隔墙：x 向一道，偶数 style 再补 z 向一道。
	if cut_x > x0 + main_u + 0.8 and cut_x < x1 - 0.8:
		_sub_wall_x(wall, cut_x - 0.06, cut_x + 0.06, z0 + T, z1 - T, H,
			[[door_z - 0.50, door_z + 0.50]], 2.02)
	if cut_z > z0 + 1.0 and cut_z < z1 - 1.0:
		_sub_wall_z(wall, cut_z - 0.06, cut_z + 0.06, x0 + T + main_u,
			x1 - T, H, [[door_x2 - 0.50, door_x2 + 0.50]], 2.02)

	# 门框。前门与室内门只做贴边，不改变通行宽度。
	_sub_door_frame(trim, door_x, front, z0 if front == 0 else z1, T, 1.10, 2.05)
	if cut_x > x0 + main_u + 0.8 and cut_x < x1 - 0.8:
		_sub_door_frame_x(trim, cut_x, door_z, 1.00, 2.02)
	if cut_z > z0 + 1.0 and cut_z < z1 - 1.0:
		_sub_door_frame(trim, door_x2, 0, cut_z, 0.06, 1.00, 2.02)

	# 开着的前门。绕铰链转进室内，不做碰撞。
	var leaf_ang := -1.15 if front == 0 else 1.15
	var hinge := Vector3(door_x - 0.55, 0.0, (z0 + 0.10) if front == 0 else (z1 - 0.10))
	var ldir := Vector3(cos(leaf_ang), 0.0, -sin(leaf_ang))
	_add_oriented_box(door_b, hinge + ldir * 0.52 + Vector3(0.0, 1.02, 0.0),
		Vector3(1.04, 2.02, 0.05), Vector3(0.0, leaf_ang, 0.0))

	# 车库门：一块卷帘金属板，不做门洞。
	if garage:
		var gz0 := z0 - 0.03 if front == 0 else z1 - 0.02
		var gz1 := z0 + 0.02 if front == 0 else z1 + 0.03
		metal.box(Vector3(x0 + 0.15, 0.08, gz0), Vector3(x0 + GARAGE_W - 0.15, 2.30, gz1), 63)
		for k in range(5):
			var yy := 0.34 + float(k) * 0.40
			trim.box(Vector3(x0 + 0.18, yy, gz0 - 0.02 if front == 0 else gz0),
				Vector3(x0 + GARAGE_W - 0.18, yy + 0.035, gz1 + 0.02 if front == 1 else gz1), 63)

	# 窗户：前墙两扇，风格 >=2 时侧墙再一扇。窗是贴面，不切墙。
	var glass_lit := _ob("glass_lit", mats, fb)
	var glass_dark := _ob("glass_dark", mats, fb)
	var glassb := glass_lit if lit else glass_dark
	var front_plane := z0 - 0.05 if front == 0 else z1 + 0.05
	var out_sign := -1.0 if front == 0 else 1.0
	var wx0 := x0 + main_u + 0.45
	var wx1 := x1 - 0.45
	for k in range(2):
		var wx := lerpf(wx0, wx1, 0.20 + 0.58 * float(k))
		if absf(wx - door_x) < 0.90:
			wx += 1.20 if wx < door_x else -1.20
		if wx < wx0 or wx > wx1:
			continue
		_sub_window(trim, glassb, Vector3(wx, 1.58, front_plane), true, out_sign)
	if style >= 2 and not garage:
		var wz := z0 + d * 0.58
		_sub_window(trim, glassb, Vector3(x0 - 0.05, 1.58, wz), false, -1.0)
		_sub_window(trim, glassb, Vector3(x1 + 0.05, 1.58, wz), false, 1.0)

	# 屋顶：人字坡 + 两端山墙。悬挑 0.35 m。
	var rh := 0.82 + float(style) * 0.07
	var ov := 0.35
	var xc := (x0 + x1) * 0.5
	var ex0 := x0 - ov
	var ex1 := x1 + ov
	var ez0 := z0 - ov
	var ez1 := z1 + ov
	var nl := Vector3(-rh, (xc - ex0), 0.0).normalized()
	var nr := Vector3(rh, (ex1 - xc), 0.0).normalized()
	# 屋面顶点倒序（正面朝外上，从街面可见）；旧绕向从外侧被剔除，
	# 房子看起来像被掀了顶。谷仓屋面用 CULL_DISABLED 规避，这里直接修绕向。
	roof.quad(Vector3(xc, H + rh, ez0), Vector3(xc, H + rh, ez1),
		Vector3(ex0, H, ez1), Vector3(ex0, H, ez0), nl)
	roof.quad(Vector3(ex1, H, ez0), Vector3(ex1, H, ez1),
		Vector3(xc, H + rh, ez1), Vector3(xc, H + rh, ez0), nr)
	roof.triangle(Vector3(ex1, H, ez0), Vector3(xc, H + rh, ez0),
		Vector3(ex0, H, ez0), Vector3(0.0, 0.0, -1.0))
	roof.triangle(Vector3(xc, H + rh, ez1), Vector3(ex1, H, ez1),
		Vector3(ex0, H, ez1), Vector3(0.0, 0.0, 1.0))
	if style == 3:
		wood.box(Vector3(x0 + w * 0.72, H + rh * 0.55, z0 + d * 0.35),
			Vector3(x0 + w * 0.72 + 0.55, H + rh + 0.65, z0 + d * 0.35 + 0.55), 63)

	# 门廊：两种风格各一半。
	if style == 0 or style == 2:
		var pz0 := z0 - 1.35 if front == 0 else z1
		var pz1 := z0 if front == 0 else z1 + 1.35
		trim.box(Vector3(door_x - 1.05, 0.0, pz0), Vector3(door_x + 1.05, 0.10, pz1), 63)
		for px in [door_x - 0.95, door_x + 0.95]:
			wood.box(Vector3(px - 0.07, 0.0, (pz0 + pz1) * 0.5 - 0.50),
				Vector3(px + 0.07, 2.18, (pz0 + pz1) * 0.5 + 0.50), 63)
		trim.box(Vector3(door_x - 1.12, 2.18, (pz0 + pz1) * 0.5 - 0.62),
			Vector3(door_x + 1.12, 2.28, (pz0 + pz1) * 0.5 + 0.62), 63)

	# 室内陈设：客厅沙发/茶几，卧室床与床头柜，厨房台面。
	if int(f.get("empty", 0)) == 0:
		var ix0 := x0 + T + 0.18
		var ix1 := x1 - T - 0.18
		var iz0 := z0 + T + 0.18
		var iz1 := z1 - T - 0.18
		var room_z1 := (cut_z - 0.10) if cut_z > 0.0 else lerpf(iz0, iz1, 0.55)
		var front_depth := room_z1 - iz0
		if front_depth > 2.0:
			_add_oriented_box(furn, Vector3(lerpf(ix0, ix1, 0.42), 0.40, iz0 + 0.62),
				Vector3(1.75, 0.72, 0.80), Vector3(0.0, 0.0, 0.0))
			_add_oriented_box(wood, Vector3(lerpf(ix0, ix1, 0.42), 0.24, iz0 + 1.45),
				Vector3(0.92, 0.42, 0.56), Vector3(0.0, 0.0, 0.0))
			_add_oriented_box(glass_dark, Vector3(lerpf(ix0, ix1, 0.42), 0.52, iz0 + 0.10),
				Vector3(1.10, 0.62, 0.10), Vector3(0.0, 0.0, 0.0))
		if iz1 - room_z1 > 2.0:
			_add_oriented_box(furn, Vector3(ix1 - 0.95, 0.30, iz1 - 1.12),
				Vector3(1.48, 0.52, 1.95), Vector3(0.0, 0.0, 0.0))
			_add_oriented_box(wood, Vector3(ix1 - 0.95, 0.30, iz1 - 2.28),
				Vector3(0.52, 0.56, 0.44), Vector3(0.0, 0.0, 0.0))
		if garage:
			_add_oriented_box(trim, Vector3(x0 + GARAGE_W + 0.32, 0.46, iz1 - 1.30),
				Vector3(0.58, 0.88, 2.10), Vector3(0.0, 0.0, 0.0))

func _sub_wall_z(b: Geom.Builder, z0: float, z1: float, x0: float, x1: float,
		H: float, gaps: Array, lintel := 2.05) -> void:
	var cur := x0
	for g in gaps:
		var a: float = maxf(x0, float(g[0]))
		var c: float = minf(x1, float(g[1]))
		if c <= cur:
			continue
		if a > cur:
			b.box(Vector3(cur, 0.0, z0), Vector3(a, H, z1), SIDE_FACES)
		if lintel < H:
			b.box(Vector3(a, lintel, z0), Vector3(c, H, z1), SIDE_FACES)
		cur = maxf(cur, c)
	if cur < x1:
		b.box(Vector3(cur, 0.0, z0), Vector3(x1, H, z1), SIDE_FACES)

func _sub_wall_x(b: Geom.Builder, x0: float, x1: float, z0: float, z1: float,
		H: float, gaps: Array, lintel := 2.05) -> void:
	var cur := z0
	for g in gaps:
		var a: float = maxf(z0, float(g[0]))
		var c: float = minf(z1, float(g[1]))
		if c <= cur:
			continue
		if a > cur:
			b.box(Vector3(x0, 0.0, cur), Vector3(x1, H, a), SIDE_FACES)
		if lintel < H:
			b.box(Vector3(x0, lintel, a), Vector3(x1, H, c), SIDE_FACES)
		cur = maxf(cur, c)
	if cur < z1:
		b.box(Vector3(x0, 0.0, cur), Vector3(x1, H, z1), SIDE_FACES)

func _sub_door_frame(b: Geom.Builder, door_x: float, front: int, z: float,
		T: float, width: float, h: float) -> void:
	var zz := z - 0.05 if front == 0 else z + 0.05
	var half := width * 0.5 + 0.05
	b.box(Vector3(door_x - half, 0.0, zz - 0.03), Vector3(door_x - half + 0.06, h + 0.06, zz + 0.03), 63)
	b.box(Vector3(door_x + half - 0.06, 0.0, zz - 0.03), Vector3(door_x + half, h + 0.06, zz + 0.03), 63)
	b.box(Vector3(door_x - half, h, zz - 0.03), Vector3(door_x + half, h + 0.06, zz + 0.03), 63)

func _sub_door_frame_x(b: Geom.Builder, door_x: float, door_z: float,
		width: float, h: float) -> void:
	var half := width * 0.5 + 0.05
	b.box(Vector3(door_x - 0.03, 0.0, door_z - half), Vector3(door_x + 0.03, h + 0.06, door_z - half + 0.06), 63)
	b.box(Vector3(door_x - 0.03, 0.0, door_z + half - 0.06), Vector3(door_x + 0.03, h + 0.06, door_z + half), 63)
	b.box(Vector3(door_x - 0.03, h, door_z - half), Vector3(door_x + 0.03, h + 0.06, door_z + half), 63)

func _sub_window(trim: Geom.Builder, glassb: Geom.Builder, p: Vector3,
		along_x: bool, out_sign: float) -> void:
	var fw := 1.06
	var fh := 1.16
	var gt := 0.03
	if along_x:
		trim.box(p + Vector3(-fw * 0.5, -fh * 0.5, -0.04),
			p + Vector3(fw * 0.5, fh * 0.5, 0.04), 63)
		glassb.box(p + Vector3(-0.44, -0.50, out_sign * 0.045 - gt * 0.5),
			p + Vector3(0.44, 0.50, out_sign * 0.045 + gt * 0.5), 63)
		trim.box(p + Vector3(-0.025, -0.50, out_sign * 0.050 - 0.02),
			p + Vector3(0.025, 0.50, out_sign * 0.050 + 0.02), 63)
	else:
		trim.box(p + Vector3(-0.04, -fh * 0.5, -fw * 0.5),
			p + Vector3(0.04, fh * 0.5, fw * 0.5), 63)
		glassb.box(p + Vector3(out_sign * 0.045 - gt * 0.5, -0.50, -0.44),
			p + Vector3(out_sign * 0.045 + gt * 0.5, 0.50, 0.44), 63)
		trim.box(p + Vector3(out_sign * 0.050 - 0.02, -0.50, -0.025),
			p + Vector3(out_sign * 0.050 + 0.02, 0.50, 0.025), 63)

func _out_terrain_builders(data, mats: Dictionary, builders: Dictionary,
		ceiling: bool) -> void:
	var heights: PackedFloat32Array = data.ceil_terrain if ceiling else data.terrain
	if heights.is_empty():
		return
	var n: int = Data.TERRAIN_N
	var step: float = float(data.cell) / float(Data.TERRAIN_SUB)
	var mesh_lo: int = 1
	var mesh_hi: int = Data.TERRAIN_MESH_N
	var sample_step: int = 1
	if ceiling:
		sample_step = 2
	elif str(data.outdoor_kit) == "cave":
		# 洞穴地板渲染降采样；碰撞由 _out_floor_collision 单独全分辨率生成。
		sample_step = 2
	elif str(data.outdoor_kit) == "ocean":
		# 海床的波长都在 40 m 以上，4.8 m 一格足够；水面网格仍保持 17×17。
		sample_step = 2
	elif str(data.outdoor_kit) == "field":
		# 麦田只有一个 76 m 波长的缓坡，5.2 m 一格足够；
		# 碰撞另按 19×19 全分辨率重建，脚下仍是细地面。
		sample_step = 2
	var kit := str(data.outdoor_kit)

	# 先算顶点法线。边界样本使用外圈多存的那一圈，
	# 相邻块共享边两侧用同一批世界高度，法线不会在接缝处翻折。
	# 只算网格真正会用到的采样点：field 的渲染步长是 2，9×9 就够，
	# 原实现把 19×19 全算了一遍，其中 280 个点没有任何四边形读取。
	var normals := PackedVector3Array()
	normals.resize(n * n)
	for j in range(mesh_lo, mesh_hi + 1, sample_step):
		var jl := maxi(j - 1, 0)
		var jr := mini(j + 1, n - 1)
		for i in range(mesh_lo, mesh_hi + 1, sample_step):
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, n - 1)
			var dx := (heights[j * n + ir] - heights[j * n + il]) / (float(ir - il) * step)
			var dz := (heights[jr * n + i] - heights[jl * n + i]) / (float(jr - jl) * step)
			var nr := Vector3(-dx, 1.0, -dz).normalized()
			if ceiling:
				nr = -nr
			normals[j * n + i] = nr

	for j in range(mesh_lo, mesh_hi, sample_step):
		var j1 := mini(j + sample_step, mesh_hi)
		for i in range(mesh_lo, mesh_hi, sample_step):
			var i1 := mini(i + sample_step, mesh_hi)
			if i1 <= i or j1 <= j:
				continue
			# 洞顶只在离地板足够高的地方生成；岩壁处让地板自然升到洞顶。
			if ceiling:
				var min_gap := 1.0e9
				for jj in [j, j1]:
					for ii in [i, i1]:
						var idx0: int = int(jj) * n + int(ii)
						min_gap = minf(min_gap, heights[idx0] - data.terrain[idx0])
				if min_gap < 0.35:
					continue

			var key := "ceil" if ceiling else _out_surface_mat(kit, _out_avg_surface(data, i, j))
			var b: Geom.Builder = builders.get(key)
			if b == null:
				b = Geom.Builder.new()
				b.mat = mats.get(key, mats.values()[0])
				b.want_tangents = false
				b.want_uv = false
				builders[key] = b

			var x0 := float(i - 1) * step
			var x1 := float(i1 - 1) * step
			var z0 := float(j - 1) * step
			var z1 := float(j1 - 1) * step
			var p00 := Vector3(x0, heights[j * n + i], z0)
			var p10 := Vector3(x1, heights[j * n + i1], z0)
			var p01 := Vector3(x0, heights[j1 * n + i], z1)
			var p11 := Vector3(x1, heights[j1 * n + i1], z1)
			var n00 := normals[j * n + i]
			var n10 := normals[j * n + i1]
			var n01 := normals[j1 * n + i]
			var n11 := normals[j1 * n + i1]

			# 绕向：地板写成从上方看 CW（geometric 朝下），可见与可碰撞
			# 面朝上；洞顶反之（从下方看 CW），玩家在洞内抬头可碰撞。
			# 旧写法按 quad 注释的"从法线侧看逆时针"传入，实测整层地板
			# 从上方被剔除且 Body/Ray 全部穿过（diag_spawn_ground 复现）。
			if ceiling:
				b.tri_n(p00, p01, p10, n00, n01, n10)
				b.tri_n(p10, p01, p11, n10, n01, n11)
			else:
				b.tri_n(p00, p10, p01, n00, n10, n01)
				b.tri_n(p10, p11, p01, n10, n11, n01)
	return

## 洞穴地板碰撞：按 19×19 全分辨率重建，只写三角形顶点。
## 渲染网格可以降采样，碰撞不能；否则玩家会在碎石坡上浮起或陷进去。
func _out_floor_collision(data) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var h: PackedFloat32Array = data.terrain
	var n: int = Data.TERRAIN_N
	var step: float = float(data.cell) / float(Data.TERRAIN_SUB)
	for j in range(1, Data.TERRAIN_MESH_N):
		var j1 := j + 1
		for i in range(1, Data.TERRAIN_MESH_N):
			var i1 := i + 1
			var x0 := float(i - 1) * step
			var x1 := float(i1 - 1) * step
			var z0 := float(j - 1) * step
			var z1 := float(j1 - 1) * step
			var p00 := Vector3(x0, h[j * n + i], z0)
			var p10 := Vector3(x1, h[j * n + i1], z0)
			var p01 := Vector3(x0, h[j1 * n + i], z1)
			var p11 := Vector3(x1, h[j1 * n + i1], z1)
			# 从上方看 CW（geometric 朝下），玩家与射线从上方可碰撞。
			faces.append(p00); faces.append(p10); faces.append(p01)
			faces.append(p10); faces.append(p11); faces.append(p01)
	return faces

func _out_avg_surface(data, i: int, j: int) -> int:
	if data.surface.is_empty():
		return Data.SURF_ROCK
	var n: int = Data.TERRAIN_N
	var a := int(data.surface[j * n + i])
	var b := int(data.surface[j * n + i + 1])
	var c := int(data.surface[(j + 1) * n + i])
	var d := int(data.surface[(j + 1) * n + i + 1])
	# 麦田的五种地表是相邻的枚举值，取平均会把耕地和草地混成泥地。
	# 这里按多数票决定一个四边形用哪种材质，田边才是清楚的界线。
	# 四个值直接比较，按首次出现顺序、严格大于才换人：与原来
	# 「Dictionary 计数 + keys() 插入序」的结果逐位一致，但不再每格
	# 分配一个字典（一块 64 个四边形）。
	if str(data.outdoor_kit) == "field":
		var best := a
		var best_n := 1
		if b == a:
			best_n += 1
		if c == a:
			best_n += 1
		if d == a:
			best_n += 1
		if b != a:
			var nb := 1
			if c == b:
				nb += 1
			if d == b:
				nb += 1
			if nb > best_n:
				best_n = nb
				best = b
		if c != a and c != b:
			var nc := 1
			if d == c:
				nc += 1
			if nc > best_n:
				best_n = nc
				best = c
		# d 若是第四个不同的值，计数只有 1，不可能严格大于 best_n。
		return best
	return int((a + b + c + d) / 4)

func _out_surface_mat(kit: String, code: int) -> String:
	match kit:
		"mountain":
			match code:
				Data.SURF_SNOW:
					return "snow"
				Data.SURF_ICE:
					return "ice"
				Data.SURF_SCREE:
					return "scree"
				_:
					return "rock"
		"abstract":
			match code:
				Data.SURF_ABS_B:
					return "abs_b"
				Data.SURF_ABS_C:
					return "abs_c"
				_:
					return "abs_a"
		"cave":
			match code:
				Data.SURF_MOSS:
					return "moss"
				Data.SURF_WATERBED:
					return "wet"
				_:
					return "rock"
		"ocean":
			match code:
				Data.SURF_ROCK:
					return "rock"
				Data.SURF_SCREE:
					return "scree"
				Data.SURF_MOSS:
					return "moss"
				_:
					return "seabed"
		"city":
			match code:
				Data.SURF_ASPHALT:
					return "asphalt"
				Data.SURF_SIDEWALK:
					return "sidewalk"
				_:
					return "plaza"
		"suburb":
			match code:
				Data.SURF_ASPHALT:
					return "asphalt"
				Data.SURF_SIDEWALK:
					return "sidewalk"
				_:
					return "lawn"
		"field":
			match code:
				Data.SURF_FIELD_GRASS:
					return "grass"
				Data.SURF_FIELD_DIRT:
					return "dirt"
				Data.SURF_FIELD_WATERBED:
					return "waterbed"
				Data.SURF_FIELD_YARD:
					return "yard"
				_:
					return "soil"
		_:
			return "rock"

func _out_water(holder: Node3D, data, mats: Dictionary) -> void:
	if str(data.outdoor_kit) == "ocean":
		_out_ocean_water(holder, data, mats)
		return
	# 同一层每块的水面尺寸完全相同，PlaneMesh 只建一次。
	var key := float(data.size)
	var pm: PlaneMesh = _water_plane_cache.get(key)
	if pm == null:
		pm = PlaneMesh.new()
		pm.size = Vector2(float(data.size), float(data.size))
		_water_plane_cache[key] = pm
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = mats.get("water", null)
	mi.position = Vector3(float(data.size) * 0.5, float(data.water_y), float(data.size) * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "TerrainWater"
	holder.add_child(mi)

## L7：水面逐块生成。顶点按海床深度染色，露出水面的顶点 alpha=0，
## 于是岛屿边缘自然淡出，不需要额外裁剪；相邻块在共享边采同一点，接缝处颜色一致。
func _out_ocean_water(holder: Node3D, data, mats: Dictionary) -> void:
	var heights: PackedFloat32Array = data.terrain
	if heights.is_empty():
		return
	var n: int = Data.TERRAIN_N
	var mesh_n: int = Data.TERRAIN_MESH_N
	var step: float = float(data.cell) / float(Data.TERRAIN_SUB)
	var wy := float(data.water_y)
	var count := mesh_n
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize(count * count)
	norms.resize(count * count)
	cols.resize(count * count)
	# 近岸偏青绿，深海偏墨蓝。rgb 是水色，alpha 是覆盖度。
	var shallow := Color(0.20, 0.52, 0.55)
	var deep := Color(0.012, 0.075, 0.115)
	for j in range(count):
		var z := float(j) * step
		for i in range(count):
			var vi := j * count + i
			verts[vi] = Vector3(float(i) * step, wy, z)
			norms[vi] = Vector3.UP
			var h := heights[(j + 1) * n + (i + 1)]
			var depth := wy - h
			if depth <= 0.02:
				cols[vi] = Color(deep.r, deep.g, deep.b, 0.0)
			else:
				var t := clampf(depth / 18.0, 0.0, 1.0)
				var c := shallow.lerp(deep, t)
				cols[vi] = Color(c.r, c.g, c.b, lerpf(0.34, 0.88, t))
	for j in range(mesh_n - 1):
		for i in range(mesh_n - 1):
			var a := j * count + i
			var b := j * count + i + 1
			var c := (j + 1) * count + i
			var d := (j + 1) * count + i + 1
			# 整格都在水面之上就不生成。
			var h00 := heights[(j + 1) * n + (i + 1)]
			var h10 := heights[(j + 1) * n + (i + 2)]
			var h01 := heights[(j + 2) * n + (i + 1)]
			var h11 := heights[(j + 2) * n + (i + 2)]
			if h00 >= wy and h10 >= wy and h01 >= wy and h11 >= wy:
				continue
			idx.append(a); idx.append(c); idx.append(b)
			idx.append(b); idx.append(c); idx.append(d)
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if mats.get("ocean_water", null) != null:
		am.surface_set_material(0, mats["ocean_water"])
	var mi := MeshInstance3D.new()
	mi.name = "OceanWater"
	mi.mesh = am
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)

func _out_features(holder: Node3D, data, mats: Dictionary) -> void:
	var fb := {}
	for f in data.features:
		var t := str(f.get("type", ""))
		match t:
			"rockwall":
				_out_rockwall(holder, f, mats, fb)
			"boulder":
				_out_boulder(holder, f, mats, fb)
			"rubble":
				_out_rubble(data, f, mats, fb)
			"stalactite", "stalagmite", "column":
				_out_spike(f, mats, fb)
			"fungus":
				_out_fungus(f, mats, fb)
			"bone":
				_out_bone(f, mats, fb)
			"tar_pool":
				_out_tar_pool(f, mats, fb)
			"marker":
				_out_marker(f, mats, fb)
			"tree":
				_out_tree(holder, f, mats, fb)
			"ice_shard":
				_out_ice_shard(f, mats, fb)
			"tent":
				_out_tent(holder, f, mats, fb)
			"corpse":
				_out_corpse(f, mats, fb)
			"float_block", "slab", "monolith", "glitch_plane":
				_out_float_block(holder, f, mats, fb)
			"ocean_deck":
				_out_ocean_deck(holder, f, mats, fb)
			"ocean_ramp":
				_out_ocean_ramp(holder, f, mats, fb)
			"wreck":
				_out_wreck(holder, f, mats, fb)
			"ruin":
				_out_ruin(holder, f, mats, fb)
			"pipes":
				_out_ocean_pipes(holder, f, mats, fb)
			"tar_mound":
				_out_tar_mound(holder, f, mats, fb)
			"reef":
				_out_reef(holder, f, mats, fb)
			"tear":
				_out_tear(holder, data, f)
	for key in fb.keys():
		var mi := _add_builder(holder, fb[key])
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func _ob(key: String, mats: Dictionary, fb: Dictionary) -> Geom.Builder:
	var b: Geom.Builder = fb.get(key)
	if b != null:
		return b
	b = Geom.Builder.new()
	b.mat = mats.get(key, mats.values()[0])
	b.want_tangents = false
	b.want_uv = false
	fb[key] = b
	return b

func _out_rockwall(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var size: Vector3 = f.get("size", Vector3(2, 3, 2))
	var sv := int(f.get("seed", 0))
	var b := _ob("rock", mats, fb)
	var center := pos + Vector3(0, size.y * 0.5, 0)
	var rad := clampf(minf(size.x, size.z) * 0.52, 0.7, 3.2)
	var levels := maxi(2, int(ceil(size.y / (rad * 1.35))))
	# 一整块盒子读起来像建筑。改成上下叠起来的几团不规则岩块，
	# 碰撞用同样位置的球形近似，玩家不会撞到看不见的直角边。
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	holder.add_child(body)
	for k in range(levels):
		var yy := pos.y + rad * (0.55 + float(k) * 1.05)
		if yy > pos.y + size.y + rad * 0.5:
			break
		var ox := (Grid.noise01(sv, k, 3, 0x51A1) - 0.5) * size.x * 0.45
		var oz := (Grid.noise01(sv, k, 4, 0x51A2) - 0.5) * size.z * 0.45
		var rr := rad * (0.82 + 0.35 * Grid.noise01(sv, k, 5, 0x51A3))
		var rp := Vector3(center.x + ox, yy, center.z + oz)
		_add_rock(b, rp, rr, sv + k * 13)
		if k == 0 or k == levels - 1:
			var side := Vector3(
				(Grid.noise01(sv, k, 6, 0x51A4) - 0.5) * size.x * 0.8,
				0.0,
				(Grid.noise01(sv, k, 7, 0x51A5) - 0.5) * size.z * 0.8)
			_add_rock(b, rp + side, rr * 0.70, sv + k * 17 + 5)
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = rr * 0.90
		cs.shape = sh
		cs.position = rp
		body.add_child(cs)

func _out_boulder(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var r := float(f.get("radius", 0.6))
	var sv := int(f.get("seed", 0))
	var b := _ob("rock", mats, fb)
	_add_rock(b, pos, r, sv)
	_add_rock(b, pos + Vector3(r * 0.45, -r * 0.2, r * 0.2), r * 0.62, sv + 7)
	if not bool(f.get("float", false)) and r > 1.05:
		_out_sphere_body(holder, pos + Vector3(0, r * 0.35, 0), r * 0.72)

func _out_rubble(data, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var radius := float(f.get("radius", 2.0))
	var count := int(f.get("count", 8))
	var sv := int(f.get("seed", 0))
	var b := _ob("rock", mats, fb)
	for k in range(count):
		var ang := TAU * float(k) / float(maxi(count, 1)) + Grid.noise01(sv, k, 1, 0x7A11) * 1.7
		var rr := radius * (0.12 + 0.85 * Grid.noise01(sv, k, 2, 0x7A12))
		var lx := pos.x + cos(ang) * rr
		var lz := pos.z + sin(ang) * rr
		var gy := _terrain_h(data, lx, lz)
		var pr := 0.14 + 0.55 * Grid.noise01(sv, k, 3, 0x7A13)
		_add_rock(b, Vector3(lx, gy - pr * 0.25, lz), pr, sv + k * 5)
	# 两三块塌下来的平整石板。
	for k in range(2):
		var lx2 := pos.x + (Grid.noise01(sv, k, 4, 0x7A14) - 0.5) * radius * 1.4
		var lz2 := pos.z + (Grid.noise01(sv, k, 5, 0x7A15) - 0.5) * radius * 1.4
		var gy2 := _terrain_h(data, lx2, lz2)
		_add_oriented_box(b, Vector3(lx2, gy2 + 0.10, lz2),
			Vector3(0.8 + 1.4 * Grid.noise01(sv, k, 6, 0x7A16), 0.14,
				0.5 + 1.1 * Grid.noise01(sv, k, 7, 0x7A17)),
			Vector3(0.0, Grid.noise01(sv, k, 8, 0x7A18) * TAU, 0.0))

func _out_spike(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var t := str(f.get("type", "stalagmite"))
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var h := float(f.get("height", 1.0))
	var r := float(f.get("radius", 0.2))
	var sv := int(f.get("seed", 0))
	var b := _ob("rock", mats, fb)
	var tip := pos + Vector3(0, -h, 0) if t == "stalactite" else pos + Vector3(0, h, 0)
	_add_cone(b, pos, tip, r, 7)
	if t == "column":
		_add_cone(b, tip, pos, r * 0.8, 7)

func _out_fungus(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var r := float(f.get("radius", 0.3))
	var count := int(f.get("count", 3))
	var sv := int(f.get("seed", 0))
	var b := _ob("fungus", mats, fb)
	for k in range(count):
		var ox := (Grid.noise01(sv, k, 1, 0x8B01) - 0.5) * r * 3.0
		var oz := (Grid.noise01(sv, k, 2, 0x8B02) - 0.5) * r * 3.0
		var rr := r * (0.35 + 0.65 * Grid.noise01(sv, k, 3, 0x8B03))
		var p := pos + Vector3(ox, rr * 0.7, oz)
		_add_octa(b, p, rr, sv + k * 11)

func _out_bone(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var sv := int(f.get("seed", 0))
	var b := _ob("bone", mats, fb)
	for k in range(4):
		var ang := yaw + float(k) * 0.8
		var off := Vector3(cos(ang), 0.0, sin(ang)) * (0.18 + 0.22 * Grid.noise01(sv, k, 1, 0x9C01))
		_add_oriented_box(b, pos + off + Vector3(0, 0.05, 0),
			Vector3(0.055, 0.05, 0.30 + 0.26 * Grid.noise01(sv, k, 2, 0x9C02)),
			Vector3(0.0, ang, 0.0))

func _out_tar_pool(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var r := float(f.get("radius", 1.6))
	var sv := int(f.get("seed", 0))
	var b := _ob("tar", mats, fb)
	_add_disk(b, pos, r, 14)
	var rock := _ob("rock", mats, fb)
	for k in range(5):
		var ang := TAU * float(k) / 5.0
		_add_rock(rock, pos + Vector3(cos(ang) * r * 0.95, 0.05, sin(ang) * r * 0.95),
			0.10 + 0.14 * Grid.noise01(sv, k, 1, 0xAD01), sv + k)

func _out_marker(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var b := _ob("marker_post", mats, fb)
	_add_oriented_box(b, pos + Vector3(0, 1.05, 0), Vector3(0.11, 2.1, 0.11), Vector3.ZERO)
	_add_oriented_box(b, pos + Vector3(0.16, 1.92, 0), Vector3(0.34, 0.06, 0.06), Vector3(0, 0, -0.5))
	var g := _ob("marker_glow", mats, fb)
	_add_oriented_box(g, pos + Vector3(0, 1.72, 0.07), Vector3(0.52, 0.30, 0.05), Vector3.ZERO)

func _out_tree(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var h := float(f.get("height", 3.6))
	var species := int(f.get("species", 0))
	var sv := int(f.get("seed", 0))
	var trunk := _ob("trunk", mats, fb)
	var th := h * 0.52
	_add_oriented_box(trunk, pos + Vector3(0, th * 0.5, 0), Vector3(0.16 + h * 0.012, th, 0.16 + h * 0.012), Vector3.ZERO)
	var leaf := _ob("leaf%d" % (species % 4), mats, fb)
	match species % 4:
		3:
			# 白冷杉：三层锥形树冠。
			for k in range(3):
				var base := pos + Vector3(0, th + h * (0.10 + 0.19 * float(k)), 0)
				var rr := h * (0.26 - 0.055 * float(k))
				_add_cone(leaf, base, base + Vector3(0, h * 0.30, 0), rr, 7)
		2:
			# 亚马逊玫瑰木：高瘦的深绿冠。
			_add_octa(leaf, pos + Vector3(0, th + h * 0.34, 0), h * 0.24, sv)
			_add_octa(leaf, pos + Vector3(h * 0.07, th + h * 0.48, 0), h * 0.18, sv + 3)
		_:
			# 银桦 / 红橡：两三团不规则树冠。
			_add_octa(leaf, pos + Vector3(0, th + h * 0.28, 0), h * 0.30, sv)
			_add_octa(leaf, pos + Vector3(h * 0.12, th + h * 0.44, -h * 0.05), h * 0.22, sv + 3)
			if species % 4 == 1:
				_add_octa(leaf, pos + Vector3(-h * 0.10, th + h * 0.40, h * 0.08), h * 0.20, sv + 7)
	if h > 3.4:
		_out_box_body(holder, pos + Vector3(0, th * 0.5, 0), Vector3(0.26, th, 0.26), 0.0)

func _out_ice_shard(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var h := float(f.get("height", 1.4))
	var r := float(f.get("radius", 0.3))
	var sv := int(f.get("seed", 0))
	var b := _ob("ice", mats, fb)
	_add_cone(b, pos, pos + Vector3(0, h, 0), r, 5)
	_add_cone(b, pos + Vector3(r * 0.6, 0, r * 0.2), pos + Vector3(r * 0.6, h * 0.62, r * 0.2), r * 0.55, 5)
	_add_rock(_ob("rock", mats, fb), pos + Vector3(0, 0.04, 0), r * 0.9, sv)

func _out_tent(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var color := int(f.get("color", 0))
	var key := "tent_red" if color == 0 else "tent_yellow"
	var b := _ob(key, mats, fb)
	_add_tent(b, pos, yaw)
	var tarp := _ob("tent_tarp", mats, fb)
	_add_oriented_box(tarp, pos + Vector3(0, 0.03, 0), Vector3(2.9, 0.05, 3.5), Vector3(0, yaw, 0))
	_out_box_body(holder, pos + Vector3(0, 0.78, 0), Vector3(2.5, 1.56, 3.2), yaw)

func _out_corpse(f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var sv := int(f.get("seed", 0))
	var b := _ob("corpse", mats, fb)
	var rot := Vector3(0, yaw, 0)
	var basis := Basis.from_euler(rot)
	_add_oriented_box(b, pos + basis * Vector3(0, 0.14, 0), Vector3(0.56, 0.24, 1.10), rot)
	_add_octa(b, pos + basis * Vector3(0, 0.18, -0.66), 0.20, sv)
	_add_oriented_box(b, pos + basis * Vector3(0.36, 0.08, -0.10), Vector3(0.16, 0.14, 0.58), rot)
	_add_oriented_box(b, pos + basis * Vector3(-0.34, 0.06, 0.12), Vector3(0.15, 0.12, 0.62), rot)
	_add_oriented_box(b, pos + basis * Vector3(0.16, 0.07, 0.72), Vector3(0.14, 0.12, 0.64), rot)
	_add_oriented_box(b, pos + basis * Vector3(-0.18, 0.06, 0.76), Vector3(0.14, 0.12, 0.60), rot)
	# 一半埋进雪里：脚边一圈雪堆。
	var snow := _ob("snow", mats, fb)
	_add_octa(snow, pos + basis * Vector3(0, 0.03, 0.25), 0.75, sv + 5)

func _out_float_block(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var size: Vector3 = f.get("size", Vector3(2, 1, 2))
	var rot: Vector3 = f.get("rot", Vector3.ZERO)
	var color := int(f.get("color", 0))
	var emissive := bool(f.get("emissive", false))
	var key := _feature_color_key(str("abstract"), color, emissive)
	var b := _ob(key, mats, fb)
	_add_oriented_box(b, pos, size, rot)
	# 坏渲染的感觉：错位叠一层更薄的同色块。
	if bool(f.get("emissive", false)):
		_add_oriented_box(b, pos + Vector3(0.05, 0.02, -0.04),
			size * Vector3(1.01, 0.35, 1.01), rot + Vector3(0.02, 0.0, 0.01))
	if pos.y < 3.0 and maxf(size.x, maxf(size.y, size.z)) > 2.0:
		_out_box_body(holder, pos, size, rot.y)

# =====================================================================================
# L7：入口平台与海底地标
# =====================================================================================

## 入口平台。Wiki 的入口房间建在吊顶上：这里保留平台 + 支柱 + 顶板，
## 让玩家从高处跳进海里，也能沿侧面的坡道爬回来。平台顶面 = water_y + 0.825。
func _out_ocean_deck(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var size: Vector3 = f.get("size", Vector3(12.0, 0.55, 12.0))
	var conc := _ob("concrete", mats, fb)
	var rust := _ob("rust", mats, fb)
	_add_oriented_box(conc, pos, size, Vector3.ZERO)
	var roof_y := pos.y + 3.80
	_add_oriented_box(conc, Vector3(pos.x, roof_y, pos.z),
		Vector3(size.x, 0.35, size.z), Vector3.ZERO)
	var post_h := roof_y - pos.y
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var pp := Vector3(
				pos.x + float(sx) * (size.x * 0.5 - 0.55),
				pos.y + post_h * 0.5,
				pos.z + float(sz) * (size.z * 0.5 - 0.55))
			_add_oriented_box(rust, pp, Vector3(0.34, post_h, 0.34), Vector3.ZERO)
	# 背墙留一个门洞，给入口一个明确的正面。
	var wall_z := pos.z - size.z * 0.5 + 0.15
	var door_w := 1.7
	var side_w := (size.x - door_w) * 0.5
	var wall_c := pos.y + 1.60
	_add_oriented_box(conc, Vector3(pos.x - door_w * 0.5 - side_w * 0.5, wall_c, wall_z),
		Vector3(side_w, 3.20, 0.28), Vector3.ZERO)
	_add_oriented_box(conc, Vector3(pos.x + door_w * 0.5 + side_w * 0.5, wall_c, wall_z),
		Vector3(side_w, 3.20, 0.28), Vector3.ZERO)
	_add_oriented_box(conc, Vector3(pos.x, wall_c + 1.60, wall_z),
		Vector3(door_w, 0.50, 0.28), Vector3.ZERO)
	# 顶板上的木门：Wiki 的入口从 Level 6 的楼梯间通上来。
	var wood := _ob("wood", mats, fb)
	_add_oriented_box(wood, Vector3(pos.x + 2.6, roof_y + 0.20, pos.z - 2.6),
		Vector3(1.5, 0.10, 1.1), Vector3.ZERO)
	_out_box_body(holder, pos, size, 0.0)
	_out_box_body(holder, Vector3(pos.x - door_w * 0.5 - side_w * 0.5, wall_c, wall_z),
		Vector3(side_w, 3.20, 0.28), 0.0)
	_out_box_body(holder, Vector3(pos.x + door_w * 0.5 + side_w * 0.5, wall_c, wall_z),
		Vector3(side_w, 3.20, 0.28), 0.0)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var pp2 := Vector3(
				pos.x + float(sx) * (size.x * 0.5 - 0.55),
				pos.y + post_h * 0.5,
				pos.z + float(sz) * (size.z * 0.5 - 0.55))
			_out_box_body(holder, pp2, Vector3(0.34, post_h, 0.34), 0.0)

## 入水坡道。pos 是坡顶（平台边缘），沿 +X 下坡。
func _out_ocean_ramp(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var run := float(f.get("length", 4.8))
	var drop := float(f.get("drop", 3.4))
	var width := float(f.get("width", 2.6))
	var hyp := sqrt(run * run + drop * drop)
	var ang := atan2(drop, run)
	var center := Vector3(pos.x + run * 0.5, pos.y - drop * 0.5, pos.z)
	var rot := Vector3(0.0, 0.0, -ang)
	var b := _ob("concrete", mats, fb)
	_add_oriented_box(b, center, Vector3(hyp, 0.20, width), rot)
	var rust := _ob("rust", mats, fb)
	for sz in [-1.0, 1.0]:
		var rp := center + Vector3(0.0, 0.42, float(sz) * (width * 0.5 - 0.08))
		_add_oriented_box(rust, rp, Vector3(hyp, 0.08, 0.08), rot)
	_out_rot_box_body(holder, center, Vector3(hyp, 0.20, width), rot)

## 沉船：锈蚀船体 + 舱室 + 倾斜桅杆。位置已经在海床高度上。
func _out_wreck(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var sv := int(f.get("seed", 0))
	var rust := _ob("rust", mats, fb)
	var bx := Vector3(cos(yaw), 0.0, -sin(yaw))
	var bz := Vector3(sin(yaw), 0.0, cos(yaw))
	var center := pos + Vector3(0.0, 0.75, 0.0)
	var tilt := Vector3(0.12, yaw, 0.06)
	_add_oriented_box(rust, center, Vector3(6.2, 1.2, 2.2), tilt)
	var cab := center + bx * 0.8 + Vector3(0.0, 0.95, 0.0)
	_add_oriented_box(rust, cab, Vector3(2.0, 0.9, 1.7), tilt)
	var mast_a := cab + bz * 0.5 + Vector3(0.0, 0.3, 0.0)
	var mast_b := mast_a + Vector3(0.35, 3.6, 0.25)
	_add_pipe_run(rust, mast_a, mast_b, 0.08)
	for k in range(3):
		var off := float(k - 1) * 1.6
		_add_oriented_box(rust, center + bx * off + Vector3(0.0, 0.1, 0.0),
			Vector3(0.14, 0.26, 2.5), tilt)
	# 船体旁散落的碎片
	var rock := _ob("rock", mats, fb)
	for k in range(3):
		var rp := pos + bx * (2.8 + Grid.hash01(sv, k, 1, 0x7B01) * 2.4) \
			+ bz * (Grid.hash01(sv, k, 2, 0x7B02) - 0.5) * 3.0
		_add_rock(rock, rp + Vector3(0.0, 0.25, 0.0),
			0.28 + Grid.hash01(sv, k, 3, 0x7B03) * 0.45, sv + k * 11)
	_out_rot_box_body(holder, center, Vector3(6.2, 1.6, 2.2), Vector3(0.0, yaw, 0.0))

## 废墟：几段断裂的混凝土墙，部分已经倒伏。
func _out_ruin(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var sv := int(f.get("seed", 0))
	var conc := _ob("concrete", mats, fb)
	var bx := Vector3(cos(yaw), 0.0, -sin(yaw))
	var bz := Vector3(sin(yaw), 0.0, cos(yaw))
	var walls := [
		[Vector3(-2.0, 0.0, -1.2), Vector3(3.8, 2.6, 0.34), Vector3(0.03, yaw, 0.01)],
		[Vector3(2.2, 0.0, 0.4), Vector3(2.8, 1.9, 0.34), Vector3(-0.04, yaw, 0.02)],
		[Vector3(0.0, 0.0, 2.0), Vector3(3.2, 3.0, 0.34), Vector3(0.02, yaw, -0.03)],
	]
	for w in walls:
		var off: Vector3 = w[0]
		var sz: Vector3 = w[1]
		var rot: Vector3 = w[2]
		var c := pos + bx * off.x + bz * off.z + Vector3(0.0, sz.y * 0.5, 0.0)
		_add_oriented_box(conc, c, sz, rot)
		_out_rot_box_body(holder, c, Vector3(sz.x, sz.y, sz.z), Vector3(0.0, yaw, 0.0))
	_add_oriented_box(conc, pos + bx * 1.2 + Vector3(0.0, 0.18, 0.0),
		Vector3(2.8, 0.26, 1.6), Vector3(0.22, yaw, 0.08))
	var rock := _ob("rock", mats, fb)
	for k in range(4):
		var rp := pos + bx * (Grid.hash01(sv, k, 4, 0x7C01) - 0.5) * 6.0 \
			+ bz * (Grid.hash01(sv, k, 5, 0x7C02) - 0.5) * 6.0
		_add_rock(rock, rp + Vector3(0.0, 0.20, 0.0),
			0.25 + Grid.hash01(sv, k, 6, 0x7C03) * 0.5, sv + k * 13)

## 暴露的锈蚀管道：三根从海床里斜着伸出。
func _out_ocean_pipes(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var yaw := float(f.get("yaw", 0.0))
	var sv := int(f.get("seed", 0))
	var rust := _ob("rust", mats, fb)
	var bx := Vector3(cos(yaw), 0.0, -sin(yaw))
	var bz := Vector3(sin(yaw), 0.0, cos(yaw))
	for k in range(3):
		var base := pos + bx * (float(k) - 1.0) * 0.9 + bz * float(k) * 0.35
		base.y -= 0.25
		var top := base + Vector3(
			(Grid.hash01(sv, k, 7, 0x7D01) - 0.5) * 1.3,
			2.1 + Grid.hash01(sv, k, 8, 0x7D02) * 2.2,
			(Grid.hash01(sv, k, 9, 0x7D03) - 0.5) * 1.3)
		_add_pipe_run(rust, base, top, 0.15 + float(k) * 0.035)
		_add_oriented_box(rust, top, Vector3(0.5, 0.10, 0.5), Vector3(0.0, yaw, 0.0))

## 焦油堆：Wiki 的黑色冒泡堆积物。粒子只在地标出现，数量很小。
func _out_tar_mound(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var radius := float(f.get("radius", 2.2))
	var sv := int(f.get("seed", 0))
	var tar := _ob("tar", mats, fb)
	_add_rock(tar, pos + Vector3(0.0, radius * 0.28, 0.0), radius, sv)
	for k in range(3):
		var off := Vector3(
			(Grid.hash01(sv, k, 10, 0x7E01) - 0.5) * radius * 1.8,
			0.0,
			(Grid.hash01(sv, k, 11, 0x7E02) - 0.5) * radius * 1.8)
		_add_rock(tar, pos + off + Vector3(0.0, radius * 0.16, 0.0),
			radius * 0.42, sv + k * 7)
	var p := CPUParticles3D.new()
	p.amount = 6
	p.lifetime = 2.4
	p.emitting = true
	p.direction = Vector3.UP
	p.spread = 22.0
	p.gravity = Vector3(0.0, 0.55, 0.0)
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.35
	p.scale_amount_min = 0.03
	p.scale_amount_max = 0.07
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius * 0.75
	p.position = pos + Vector3(0.0, 0.45, 0.0)
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.10
	p.mesh = sm
	holder.add_child(p)

## 礁石：一圈不规则岩块，浅水处会露出水面。
func _out_reef(holder: Node3D, f: Dictionary, mats: Dictionary, fb: Dictionary) -> void:
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var radius := float(f.get("radius", 2.6))
	var sv := int(f.get("seed", 0))
	var rock := _ob("rock", mats, fb)
	for k in range(6):
		var ang := TAU * float(k) / 6.0 + Grid.hash01(sv, k, 12, 0x7F01) * 0.5
		var rr := radius * (0.45 + Grid.hash01(sv, k, 13, 0x7F02) * 0.45)
		var c := pos + Vector3(cos(ang) * radius * 0.7, rr * 0.35,
			sin(ang) * radius * 0.7)
		_add_rock(rock, c, rr, sv + k * 17)
		if k < 3:
			_out_sphere_body(holder, c, rr * 0.72)

func _feature_color_key(_kit: String, color: int, emissive: bool) -> String:
	if emissive:
		match color % 3:
			1:
				return "emit_cyan"
			2:
				return "emit_violet"
			_:
				return "emit_red"
	match color % 3:
		1:
			return "abs_b"
		2:
			return "abs_c"
		_:
			return "abs_a"

func _out_tear(holder: Node3D, data, f: Dictionary) -> void:
	if level == null or level.get("noclip_mgr") == null:
		return
	var key := "%d,%d" % [data.cx, data.cz]
	if _out_tear_chunks.has(key):
		return
	_out_tear_chunks[key] = true
	var pos: Vector3 = f.get("pos", Vector3.ZERO)
	var normal: Vector3 = f.get("normal", Vector3.UP)
	var surf := str(f.get("surface", "floor"))
	level.noclip_mgr.spawn_tear(holder.position + pos, normal, _pick_tear_target(), surf)

func _out_walk_points(holder: Node3D, data) -> Array:
	var out: Array = []
	var cell := float(data.cell)
	var kit := str(data.outdoor_kit)
	# 城市的阻挡矩形先摊平成一维数组（x0,z0,x1,z1 四个一组）。
	# 64 个采样点逐个扫 features 要跑 64×全部构件次字符串比较；
	# 摊平后只做 4 次浮点比较，实测 walk 段 0.15 -> 0.07 ms/块。
	var city_rects := PackedFloat32Array()
	if kit == "city":
		for f in data.features:
			var t := str(f.get("type", ""))
			if t == "building":
				var bx := float(f.get("x0", 0.0))
				var bz := float(f.get("z0", 0.0))
				city_rects.append(bx - 0.45)
				city_rects.append(bz - 0.45)
				city_rects.append(bx + float(f.get("w", 8.0)) + 0.45)
				city_rects.append(bz + float(f.get("d", 8.0)) + 0.45)
			elif t == "planter":
				var pp: Vector3 = f.get("pos", Vector3.ZERO)
				var pw := float(f.get("w", 2.0)) * 0.5 + 0.2
				var pd := float(f.get("d", 2.0)) * 0.5 + 0.2
				city_rects.append(pp.x - pw)
				city_rects.append(pp.z - pd)
				city_rects.append(pp.x + pw)
				city_rects.append(pp.z + pd)
	# 7 与 64 互质，按固定步长跳着扫，12 个点就能散在整块里。
	# 之前先把 64 格全扫一遍再抽样，白算五十多个格点的坡度。
	var start := int(Grid.noise_u32(data.cx, data.cz, 0, 0x5EED) % 64)
	for n in range(64):
		var idx := (start + n * 7) % 64
		var z := idx >> 3
		var x := idx & 7
		var lx := (float(x) + 0.5) * cell
		var lz := (float(z) + 0.5) * cell
		var y := _terrain_h(data, lx, lz)
		var slope := _terrain_slope(data, lx, lz)
		var max_slope := 0.62
		if kit == "cave":
			max_slope = 0.82
		elif kit == "abstract":
			max_slope = 0.95
		if slope > max_slope:
			continue
		if not data.ceil_terrain.is_empty():
			if _ceil_h(data, lx, lz) - y < 3.0:
				continue
		if kit == "suburb" and _sub_point_blocked(data, lx, lz):
			continue
		if kit == "field":
			if y < float(data.water_y) + 0.22:
				continue
			if _field_point_blocked(data, lx, lz):
				continue
		if kit == "city" and _city_rects_blocked(city_rects, lx, lz):
			continue
		out.append(holder.position + Vector3(lx, y + 0.24, lz))
		if out.size() >= 12:
			break
	if out.is_empty():
		if kit == "suburb":
			return [holder.position + Vector3(cell * 0.6, 0.30, cell * 4.0)]
		if kit == "city":
			# 城市空地保底：块中心是 8×8 m 广场，永远可以站人。
			return [holder.position + Vector3(float(data.size) * 0.5, 0.30,
				float(data.size) * 0.5)]
		return [holder.position + Vector3(cell * 4.0, _terrain_h(data, cell * 4.0, cell * 4.0) + 0.4, cell * 4.0)]
	return out

## 摊平后的城市阻挡矩形（x0,z0,x1,z1）。判定与 _city_point_blocked 等价。
func _city_rects_blocked(rects: PackedFloat32Array, lx: float, lz: float) -> bool:
	var i := 0
	var n := rects.size()
	while i + 3 < n:
		if lx > rects[i] and lx < rects[i + 2] \
				and lz > rects[i + 1] and lz < rects[i + 3]:
			return true
		i += 4
	return false

## 城市行走点避开楼体与花池。只查矩形，灯杆和固定件太细，采样撞上的概率可以忽略。
func _city_point_blocked(data, lx: float, lz: float) -> bool:
	for f in data.features:
		var t := str(f.get("type", ""))
		if t == "building":
			var p := Vector3(float(f.get("x0", 0.0)), 0.0, float(f.get("z0", 0.0)))
			var w := float(f.get("w", 8.0))
			var d := float(f.get("d", 8.0))
			if lx > p.x - 0.45 and lx < p.x + w + 0.45 \
					and lz > p.z - 0.45 and lz < p.z + d + 0.45:
				return true
		elif t == "planter":
			var pp: Vector3 = f.get("pos", Vector3.ZERO)
			var pw := float(f.get("w", 2.0)) * 0.5 + 0.2
			var pd := float(f.get("d", 2.0)) * 0.5 + 0.2
			if absf(lx - pp.x) < pw and absf(lz - pp.z) < pd:
				return true
	return false

## 郊区的房屋是实心的，行走点不能落在墙里或客厅中央。
## 只查房屋矩形；围栏太薄，采样点撞上的概率可以忽略。
func _sub_point_blocked(data, lx: float, lz: float) -> bool:
	for f in data.features:
		if str(f.get("type", "")) != "house":
			continue
		var p: Vector3 = f.get("pos", Vector3.ZERO)
		var w := float(f.get("w", 8.0))
		var d := float(f.get("d", 6.4))
		if lx > p.x - 0.6 and lx < p.x + w + 0.6 and lz > p.z - 0.6 and lz < p.z + d + 0.6:
			return true
	return false

## 麦田的谷仓/棚屋是实心的。树篱本来就有缺口，行走点不做额外判断。
func _field_point_blocked(data, lx: float, lz: float) -> bool:
	for f in data.features:
		if str(f.get("type", "")) != "building":
			continue
		var x0 := float(f.get("x0", 0.0))
		var z0 := float(f.get("z0", 0.0))
		var x1 := float(f.get("x1", x0 + 8.0))
		var z1 := float(f.get("z1", z0 + 6.0))
		if lx > x0 - 0.5 and lx < x1 + 0.5 and lz > z0 - 0.5 and lz < z1 + 0.5:
			return true
	return false

func _out_spawn_entity(holder: Node3D, data, walk: Array) -> Node3D:
	if not bool(data.entity):
		return null
	var kind := str(data.entity_kind)
	if kind == "" or level == null:
		return null
	var game := get_node_or_null("/root/Game")
	if game != null and str(game.get("difficulty")) == "peaceful":
		return null
	if EntityScene.get_def(kind).is_empty():
		return null
	if level.get("entities") == null:
		return null
	if (level.entities as Array).size() >= 7:
		return null
	if walk.is_empty():
		return null
	var pick: Vector3 = walk[0]
	var ec: Vector2i = data.entity_cell
	if ec.x >= 0 and ec.y >= 0 and ec.x < Grid.CHUNK_CELLS and ec.y < Grid.CHUNK_CELLS:
		var lx := (float(ec.x) + 0.5) * float(data.cell)
		var lz := (float(ec.y) + 0.5) * float(data.cell)
		pick = holder.position + Vector3(lx, _terrain_h(data, lx, lz) + 0.3, lz)
	var p = _player()
	if p != null and p.global_position.distance_to(pick) < 30.0:
		return null
	var e = EntityScene.new()
	e.setup(kind, level.def)
	e.position = pick - holder.position
	holder.add_child(e)
	(level.entities as Array).append(e)
	return e

func _terrain_h(data, lx: float, lz: float) -> float:
	return _grid_sample(data.terrain, data.cell, lx, lz)

func _ceil_h(data, lx: float, lz: float) -> float:
	if data.ceil_terrain.is_empty():
		return _terrain_h(data, lx, lz) + 5.0
	return _grid_sample(data.ceil_terrain, data.cell, lx, lz)

func _terrain_slope(data, lx: float, lz: float) -> float:
	var step := float(data.cell) / float(Data.TERRAIN_SUB)
	var dx := (_terrain_h(data, lx + step, lz) - _terrain_h(data, lx - step, lz)) / (2.0 * step)
	var dz := (_terrain_h(data, lx, lz + step) - _terrain_h(data, lx, lz - step)) / (2.0 * step)
	return sqrt(dx * dx + dz * dz)

func _grid_sample(arr: PackedFloat32Array, cell: float, lx: float, lz: float) -> float:
	if arr.is_empty():
		return 0.0
	var n: int = Data.TERRAIN_N
	var step := cell / float(Data.TERRAIN_SUB)
	var fx := lx / step + 1.0
	var fz := lz / step + 1.0
	var i0 := clampi(floori(fx), 0, n - 2)
	var j0 := clampi(floori(fz), 0, n - 2)
	var tx := clampf(fx - float(i0), 0.0, 1.0)
	var tz := clampf(fz - float(j0), 0.0, 1.0)
	var a := arr[j0 * n + i0]
	var b := arr[j0 * n + i0 + 1]
	var c := arr[(j0 + 1) * n + i0]
	var e := arr[(j0 + 1) * n + i0 + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, e, tx), tz)

func _out_box_body(holder: Node3D, center: Vector3, size: Vector3, yaw: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	body.add_child(cs)
	holder.add_child(body)

func _out_sphere_body(holder: Node3D, center: Vector3, radius: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = radius
	cs.shape = sh
	body.add_child(cs)
	holder.add_child(body)

func _out_rot_box_body(holder: Node3D, center: Vector3, size: Vector3, rot: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	body.basis = Basis.from_euler(rot)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	body.add_child(cs)
	holder.add_child(body)

# =====================================================================================
# 程序化构件：斜面盒 / 岩块 / 锥体 / 类
# =====================================================================================

func _add_oriented_box(b: Geom.Builder, center: Vector3, size: Vector3, rot: Vector3) -> void:
	var basis := Basis.from_euler(rot)
	var hx := basis.x * (size.x * 0.5)
	var hy := basis.y * (size.y * 0.5)
	var hz := basis.z * (size.z * 0.5)
	var p000 := center - hx - hy - hz
	var p100 := center + hx - hy - hz
	var p010 := center - hx + hy - hz
	var p110 := center + hx + hy - hz
	var p001 := center - hx - hy + hz
	var p101 := center + hx - hy + hz
	var p011 := center - hx + hy + hz
	var p111 := center + hx + hy + hz
	var nx := basis.x
	var ny := basis.y
	var nz := basis.z
	b.quad(p100, p101, p111, p110, nx)
	b.quad(p001, p000, p010, p011, -nx)
	b.quad(p010, p110, p111, p011, ny)
	b.quad(p001, p101, p100, p000, -ny)
	b.quad(p101, p001, p011, p111, nz)
	b.quad(p000, p100, p110, p010, -nz)

## 不规则八面体岩块：六个轴点带确定性抖动，八个三角面。
## 六个轴点的四路抖动共用同一个 (sv, k) 公共项，盐与 z 都是连续值，
## 内联成一次小循环；输出与 Grid.noise01 逐位一致。
const _ROCK_FACES := [0, 2, 4, 2, 1, 4, 1, 3, 4, 3, 0, 4,
	2, 0, 5, 1, 2, 5, 3, 1, 5, 0, 3, 5]

func _add_rock(b: Geom.Builder, center: Vector3, radius: float, sv: int) -> void:
	var pts := PackedVector3Array()
	pts.resize(6)
	var hs := (sv * 1274126177) & 0xFFFFFFFF
	var vals := PackedFloat32Array()
	vals.resize(4)
	for k in range(6):
		var dir := Vector3.RIGHT if k == 0 else (Vector3.LEFT if k == 1 else
			(Vector3.UP if k == 2 else (Vector3.DOWN if k == 3 else
			(Vector3.BACK if k == 4 else Vector3.FORWARD))))
		var hb := (hs ^ (k * 374761393)) & 0xFFFFFFFF
		for s in range(4):
			var h := (hb ^ ((1 + s) * 668265263) ^ (0x6B01 + s)) & 0xFFFFFFFF
			h = (h ^ (h >> 13)) & 0xFFFFFFFF
			h = (h * 1274126177) & 0xFFFFFFFF
			h = (h ^ (h >> 16)) & 0xFFFFFFFF
			vals[s] = float(h & 0xFFFFFF) / 16777216.0
		var r := radius * (0.72 + 0.56 * float(vals[0]))
		pts[k] = center + dir * r + Vector3(
			(float(vals[1]) - 0.5) * radius * 0.35,
			(float(vals[2]) - 0.5) * radius * 0.35,
			(float(vals[3]) - 0.5) * radius * 0.35)
	for q in range(0, 24, 3):
		var a: Vector3 = pts[_ROCK_FACES[q]]
		var c: Vector3 = pts[_ROCK_FACES[q + 1]]
		var d: Vector3 = pts[_ROCK_FACES[q + 2]]
		var n := (c - a).cross(d - a).normalized()
		if n.dot((a + c + d) / 3.0 - center) < 0.0:
			var tmp := c
			c = d
			d = tmp
			n = -n
		# n 已翻成朝外：着色法线用 n（朝外），顶点写 (a,d,c) 让
		# geometric 朝内——正面（可见/可碰撞）落在岩体外侧。
		b.triangle(a, d, c, n)

func _add_octa(b: Geom.Builder, center: Vector3, radius: float, sv: int) -> void:
	_add_rock(b, center, radius, sv)

func _add_cone(b: Geom.Builder, base: Vector3, tip: Vector3, radius: float, sides: int) -> void:
	var axis := (tip - base)
	if axis.length() < 0.001:
		return
	axis = axis.normalized()
	var up := Vector3.UP if absf(axis.y) < 0.92 else Vector3.RIGHT
	var u := axis.cross(up).normalized()
	var v := axis.cross(u).normalized()
	var ring: Array = []
	for k in range(sides):
		var ang := TAU * float(k) / float(sides)
		ring.append(base + u * cos(ang) * radius + v * sin(ang) * radius)
	for k in range(sides):
		var a: Vector3 = ring[k]
		var c: Vector3 = ring[(k + 1) % sides]
		var n := (c - a).cross(tip - a).normalized()
		if n.dot((a + c) * 0.5 - base) < 0.0:
			var tmp := a
			a = c
			c = tmp
			n = -n
		# 同 _add_rock：着色法线朝外，顶点倒序让正面落在外侧。
		b.triangle(a, tip, c, n)

func _add_disk(b: Geom.Builder, center: Vector3, radius: float, sides: int) -> void:
	var ring: Array = []
	for k in range(sides):
		var ang := TAU * float(k) / float(sides)
		ring.append(center + Vector3(cos(ang) * radius, 0.0, sin(ang) * radius))
	for k in range(sides):
		var a: Vector3 = ring[k]
		var c: Vector3 = ring[(k + 1) % sides]
		b.triangle(center, c, a, Vector3.UP)

func _add_tent(b: Geom.Builder, pos: Vector3, yaw: float) -> void:
	var basis := Basis.from_euler(Vector3(0, yaw, 0))
	var ax := basis.x * 1.15
	var az := basis.z * 1.55
	var up := basis.y * 1.55
	var bl := pos - ax - az
	var br := pos + ax - az
	var fl := pos - ax + az
	var fr := pos + ax + az
	var rl := pos + up - az
	var rr := pos + up + az
	var left_n := basis * Vector3(-0.72, 0.69, 0.0)
	var right_n := basis * Vector3(0.72, 0.69, 0.0)
	# 顶点倒序：正面（可见侧）落在帐篷外侧，着色法线仍朝外上。
	b.quad(rl, rr, fl, bl, left_n)
	b.quad(rr, rl, br, fr, right_n)
	b.triangle(br, rl, bl, -basis.z)
	b.triangle(fl, rr, fr, basis.z)

# =====================================================================================
# 室外材质 / 灯光 / 天气 / 远山
# =====================================================================================

func _outdoor_materials(kit: String) -> Dictionary:
	var ck := "out:" + kit
	if _mats.has(ck):
		return _mats[ck]
	var m := {}
	if kit == "mountain":
		m["rock"] = Geom.pbr_texture("concrete_slab_wall_02", 3.6,
			Color(0.36, 0.38, 0.41), {"normal_scale": 1.0})
		m["snow"] = Geom.pbr_texture("brushed_concrete_04", 2.8,
			Color(0.93, 0.96, 1.0), {"normal_scale": 0.60})
		m["scree"] = Geom.pbr_texture("concrete_slab_wall_02", 1.8,
			Color(0.30, 0.29, 0.27), {"normal_scale": 1.2})
		m["ice"] = _ice_material()
		m["trunk"] = Geom.plain_material("out_mtn_trunk", Color(0.24, 0.18, 0.13), 0.92)
		m["leaf0"] = Geom.plain_material("out_leaf_birch", Color(0.62, 0.72, 0.44), 0.88)
		m["leaf1"] = Geom.plain_material("out_leaf_oak", Color(0.33, 0.20, 0.14), 0.90)
		m["leaf2"] = Geom.plain_material("out_leaf_rosewood", Color(0.13, 0.24, 0.15), 0.90)
		m["leaf3"] = Geom.plain_material("out_leaf_spruce", Color(0.16, 0.26, 0.24), 0.92)
		m["tent_red"] = Geom.plain_material("out_tent_red", Color(0.56, 0.12, 0.10), 0.86)
		m["tent_yellow"] = Geom.plain_material("out_tent_yellow", Color(0.70, 0.52, 0.12), 0.86)
		m["tent_tarp"] = Geom.plain_material("out_tent_tarp", Color(0.16, 0.15, 0.13), 0.95)
		m["corpse"] = Geom.plain_material("out_corpse", Color(0.42, 0.44, 0.48), 0.92)
	elif kit == "abstract":
		var cf: Color = def.get("col_floor", Color(0.18, 0.16, 0.22))
		var cw: Color = def.get("col_wall", Color(0.65, 0.15, 0.18))
		var cc: Color = def.get("col_ceil", Color(0.24, 0.12, 0.20))
		m["abs_a"] = Geom.plain_material("out_abs_a", cf.darkened(0.06), 0.58)
		m["abs_b"] = Geom.plain_material("out_abs_b", cw, 0.52)
		m["abs_c"] = Geom.plain_material("out_abs_c", cc.lightened(0.16), 0.55)
		m["emit_red"] = _emissive_material("out_emit_red", Color(1.0, 0.16, 0.24), 1.4)
		m["emit_cyan"] = _emissive_material("out_emit_cyan", Color(0.18, 0.92, 1.0), 1.4)
		m["emit_violet"] = _emissive_material("out_emit_violet", Color(0.68, 0.30, 1.0), 1.4)
	elif kit == "ocean":
		# 海床用磨砂混凝土的扫描纹理压低亮度，读起来像被水浸透的沙泥。
		m["seabed"] = Geom.pbr_texture("concrete_floor", 5.0,
			Color(0.34, 0.33, 0.27), {"normal_scale": 0.9})
		m["scree"] = Geom.pbr_texture("brushed_concrete_04", 2.2,
			Color(0.30, 0.29, 0.26), {"normal_scale": 1.15})
		m["rock"] = Geom.pbr_texture("concrete_slab_wall_02", 3.6,
			Color(0.27, 0.30, 0.30), {"normal_scale": 1.0})
		m["moss"] = Geom.pbr_texture("brushed_concrete_04", 2.0,
			Color(0.18, 0.26, 0.19), {"normal_scale": 1.0})
		m["concrete"] = Geom.pbr_texture("concrete_slab_wall_02", 3.0,
			Color(0.40, 0.42, 0.41), {"normal_scale": 1.0})
		m["rust"] = Geom.plain_material("out_ocean_rust", Color(0.34, 0.17, 0.10), 0.82)
		m["wood"] = Geom.pbr_texture("wood", 1.6,
			Color(0.30, 0.22, 0.15), {"normal_scale": 1.0})
		m["bone"] = Geom.plain_material("out_ocean_bone", Color(0.74, 0.72, 0.63), 0.88)
		m["tar"] = _tar_material()
		m["marker_post"] = Geom.plain_material("out_ocean_marker", Color(0.20, 0.20, 0.22), 0.72)
		m["marker_glow"] = _emissive_material("out_ocean_marker_glow", Color(0.55, 0.85, 1.0), 1.1)
		m["ocean_water"] = _ocean_water_material()
	elif kit == "suburb":
		# 郊区：夜里的湿沥青、石质人行道、深绿草坪。草坪用纯色，
		# 夜里没有可读的草纹，贴图只会变成一片噪点。
		m["lawn"] = Geom.plain_material("out_sub_lawn", Color(0.34, 0.40, 0.26), 0.98)
		m["asphalt"] = Geom.pbr_texture("asphalt", 3.6, Color(0.46, 0.48, 0.50),
			{"normal_scale": 0.9, "roughness": 0.55})
		m["sidewalk"] = Geom.pbr_texture("concrete", 1.7, Color(0.66, 0.67, 0.66),
			{"normal_scale": 0.75, "roughness": 0.92})
		m["wall"] = Geom.pbr_texture("plaster", 2.4, Color(0.76, 0.73, 0.66),
			{"normal_scale": 0.55, "roughness": 0.96})
		m["roof"] = Geom.pbr_texture("concrete", 2.2, Color(0.30, 0.29, 0.31),
			{"normal_scale": 1.0, "roughness": 0.95})
		m["trim"] = Geom.plain_material("out_sub_trim", Color(0.78, 0.77, 0.71), 0.88)
		m["door"] = Geom.plain_material("out_sub_door", Color(0.20, 0.14, 0.10), 0.86)
		m["wood"] = Geom.pbr_texture("wood", 1.5, Color(0.32, 0.26, 0.19),
			{"normal_scale": 0.8, "roughness": 0.92})
		m["bark"] = Geom.plain_material("out_sub_bark", Color(0.16, 0.13, 0.10), 0.96)
		m["furn"] = Geom.plain_material("out_sub_furn", Color(0.17, 0.18, 0.20), 0.94)
		m["metal"] = Geom.plain_material("out_sub_metal", Color(0.20, 0.22, 0.24), 0.68)
		m["floor"] = Geom.pbr_texture("wood", 2.0, Color(0.38, 0.30, 0.22),
			{"normal_scale": 0.8, "roughness": 0.90})
		m["glass_lit"] = _emissive_material("out_sub_glass_lit", Color(1.0, 0.79, 0.48), 0.85)
		m["glass_dark"] = _sub_dark_glass()
		m["lamp_glow"] = _emissive_material("out_sub_lamp", Color(1.0, 0.87, 0.62), 1.1)
		m["puddle"] = _puddle_material()
		m["leaves"] = Geom.plain_material("out_sub_leaves", Color(0.25, 0.17, 0.08), 0.95)
	elif kit == "field":
		# 麦田：翻耕土、田边草、车辙土、渠底淤泥。作物会盖住大部分土面，
		# 露出来的边缘要能读出「耕地 / 草地 / 泥路」三种质感。
		# 贴图本身是浅灰扫描件，Geom 的 tint 会被提亮到接近白色；
		# 这里先拿白底材质再 duplicate，把 albedo 压成深棕/深绿，
		# 否则阴天下的泥地会泛成一片浅灰。
		m["soil"] = _field_dark_tex("brushed_concrete_04", 3.2,
			Color(0.34, 0.26, 0.16), 1.15)
		m["grass"] = _field_dark_tex("brushed_concrete_04", 2.6,
			Color(0.10, 0.14, 0.05), 0.95)
		m["dirt"] = _field_dark_tex("brushed_concrete_04", 1.6,
			Color(0.30, 0.24, 0.15), 1.2)
		m["waterbed"] = _field_dark_tex("brushed_concrete_04", 1.9,
			Color(0.17, 0.16, 0.11), 0.9)
		m["yard"] = _field_dark_tex("concrete", 2.2,
			Color(0.33, 0.30, 0.23), 0.9)
		m["track"] = _field_dark_tex("brushed_concrete_04", 0.9,
			Color(0.10, 0.075, 0.05), 1.1)
		m["barn"] = Geom.pbr_texture("wood", 1.9,
			Color(0.34, 0.25, 0.16), {"normal_scale": 0.8, "roughness": 0.94})
		# 屋面双面：从谷仓内部抬头能看到屋顶，不会直接看到天空。
		m["roof"] = Geom.pbr_texture("concrete", 2.4,
			Color(0.24, 0.23, 0.21), {"normal_scale": 0.9, "roughness": 0.95})
		(m["roof"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
		m["wood"] = Geom.pbr_texture("wood", 1.4,
			Color(0.33, 0.24, 0.15), {"normal_scale": 0.8, "roughness": 0.92})
		m["trim"] = Geom.plain_material("out_field_trim", Color(0.46, 0.38, 0.25), 0.90)
		m["door"] = Geom.plain_material("out_field_door", Color(0.24, 0.17, 0.11), 0.86)
		m["bark"] = Geom.plain_material("out_field_bark", Color(0.19, 0.15, 0.11), 0.96)
		m["hedge"] = Geom.plain_material("out_field_hedge", Color(0.17, 0.24, 0.12), 0.95)
		m["glass"] = _sub_dark_glass()
		m["lamp"] = _emissive_material("out_field_lamp", Color(1.0, 0.78, 0.45), 1.25)
		m["water"] = _field_water_material()
	elif kit == "city":
		# 城市：浅灰混凝土铺装、沥青车道、米白/灰色两类楼体。
		# 原页说建筑「bland and unassuming」，材质只留两种墙面，
		# 靠高度、窗带与屋顶设备拉开差别，不靠花哨贴图。
		m["asphalt"] = Geom.pbr_texture("asphalt", 4.0, Color(0.43, 0.44, 0.46),
			{"normal_scale": 1.0, "roughness": 0.78})
		m["sidewalk"] = Geom.pbr_texture("concrete", 1.8, Color(0.70, 0.70, 0.68),
			{"normal_scale": 0.65, "roughness": 0.92})
		m["plaza"] = Geom.pbr_texture("brushed_concrete_04", 2.6,
			Color(0.60, 0.60, 0.59), {"normal_scale": 0.55, "roughness": 0.93})
		m["wall_a"] = Geom.pbr_texture("concrete_slab_wall_02", 3.0,
			Color(0.68, 0.67, 0.64), {"normal_scale": 0.8, "roughness": 0.95})
		m["wall_b"] = Geom.pbr_texture("brushed_concrete_04", 3.2,
			Color(0.66, 0.67, 0.68), {"normal_scale": 0.8, "roughness": 0.95})
		m["trim"] = Geom.plain_material("out_city_trim", Color(0.82, 0.81, 0.77), 0.86)
		m["door"] = Geom.plain_material("out_city_door", Color(0.20, 0.17, 0.14), 0.82)
		m["roof"] = Geom.pbr_texture("concrete", 2.6, Color(0.31, 0.31, 0.32),
			{"normal_scale": 1.0, "roughness": 0.96})
		m["floor"] = Geom.pbr_texture("wood", 2.0, Color(0.36, 0.30, 0.23),
			{"normal_scale": 0.8, "roughness": 0.90})
		m["glass_dark"] = _sub_dark_glass()
		m["glass_lit"] = _emissive_material("out_city_glass_lit",
			Color(1.0, 0.80, 0.52), 0.30)
		m["lamp_glow"] = _emissive_material("out_city_lamp",
			Color(1.0, 0.86, 0.60), 1.25)
		m["metal"] = Geom.plain_material("out_city_metal", Color(0.24, 0.25, 0.27), 0.66)
		m["bark"] = Geom.plain_material("out_city_bark", Color(0.20, 0.16, 0.12), 0.96)
		m["leaf"] = Geom.plain_material("out_city_leaf", Color(0.22, 0.30, 0.18), 0.92)
		m["awning"] = Geom.plain_material("out_city_awning", Color(0.40, 0.14, 0.13), 0.82)
	else:
		# 洞穴用拉丝混凝土的扫描纹理做岩石基底：没有板材接缝，
		# 三平面投影下读起来像被水磨过的湿润岩层。
		m["rock"] = Geom.pbr_texture("brushed_concrete_04", 3.2,
			Color(0.42, 0.40, 0.37), {"normal_scale": 1.25})
		m["ceil"] = Geom.pbr_texture("brushed_concrete_04", 3.8,
			Color(0.30, 0.29, 0.27), {"normal_scale": 1.0})
		# 洞顶只从下往上看。顶棚网格的绕序在粗采样后容易和法线相反，
		# 关掉背面剔除，保证玩家永远看得到头顶的岩层。
		(m["ceil"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
		m["moss"] = Geom.pbr_texture("brushed_concrete_04", 2.0,
			Color(0.20, 0.30, 0.16), {"normal_scale": 1.0})
		m["wet"] = Geom.pbr_texture("brushed_concrete_04", 2.4,
			Color(0.24, 0.27, 0.26), {"normal_scale": 0.55})
		m["bone"] = Geom.plain_material("out_bone", Color(0.78, 0.75, 0.64), 0.86)
		m["fungus"] = _emissive_material("out_fungus", Color(0.30, 0.95, 0.78), 1.1)
		m["tar"] = _tar_material()
		m["water"] = _water_material()
		m["marker_post"] = Geom.plain_material("out_marker_post", Color(0.20, 0.20, 0.22), 0.70)
		m["marker_glow"] = _emissive_material("out_marker_glow", Color(0.62, 0.85, 1.0), 1.2)
	_mats[ck] = m
	return m

func _emissive_material(key: String, col: Color, energy: float) -> StandardMaterial3D:
	var k := "emit:" + key
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.42
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	_mats[k] = m
	return m

func _ice_material() -> StandardMaterial3D:
	if _mats.has("out:ice"):
		return _mats["out:ice"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.52, 0.70, 0.88)
	m.roughness = 0.12
	m.metallic = 0.18
	m.emission_enabled = true
	m.emission = Color(0.20, 0.40, 0.58)
	m.emission_energy_multiplier = 0.10
	_mats["out:ice"] = m
	return m

func _sub_dark_glass() -> StandardMaterial3D:
	if _mats.has("out:sub_dark_glass"):
		return _mats["out:sub_dark_glass"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.035, 0.045, 0.065)
	m.roughness = 0.08
	m.metallic = 0.45
	m.emission_enabled = true
	m.emission = Color(0.05, 0.07, 0.11)
	m.emission_energy_multiplier = 0.18
	_mats["out:sub_dark_glass"] = m
	return m

func _puddle_material() -> StandardMaterial3D:
	if _mats.has("out:sub_puddle"):
		return _mats["out:sub_puddle"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.045, 0.055, 0.075, 0.62)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.04
	m.metallic = 0.55
	m.emission_enabled = true
	m.emission = Color(0.05, 0.07, 0.11)
	m.emission_energy_multiplier = 0.35
	_mats["out:sub_puddle"] = m
	return m

## 麦田地面：取白底 PBR 材质再压深 albedo，保留法线/粗糙度贴图。
func _field_dark_tex(id: String, tile: float, col: Color, normal_scale: float) -> StandardMaterial3D:
	var base := Geom.pbr_texture(id, tile, Color.WHITE, {"normal_scale": normal_scale})
	var m := base.duplicate() as StandardMaterial3D
	if m == null:
		m = base
	m.albedo_color = col
	m.roughness = 0.98
	return m

## L10 的水：原页写「清澈、含氧高、带土腥味」。用低粗糙度的浅灰绿，
## 只留一点自发光，阴天里仍能看出水面，不会变成一块黑玻璃。
func _field_water_material() -> StandardMaterial3D:
	if _mats.has("out:field_water"):
		return _mats["out:field_water"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.40, 0.36, 0.66)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.07
	m.metallic = 0.10
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = Color(0.035, 0.055, 0.045)
	m.emission_energy_multiplier = 0.18
	_mats["out:field_water"] = m
	return m

func _water_material() -> StandardMaterial3D:
	if _mats.has("out:water"):
		return _mats["out:water"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.080, 0.190, 0.210, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.06
	m.metallic = 0.18
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	# 极弱的水下荧光：让暗河在洞穴里能自己浮出一条边，
	# 不依赖玩家手电或偶然靠近的菌光。
	m.emission_enabled = true
	m.emission = Color(0.020, 0.070, 0.090)
	m.emission_energy_multiplier = 0.25
	_mats["out:water"] = m
	return m

## L7 的海面：颜色和透明度全部来自顶点色，近岸青绿、深海墨蓝。
## 材质本身不写死颜色，所有块共用同一份，减少状态切换。
func _ocean_water_material() -> StandardMaterial3D:
	if _mats.has("out:ocean_water"):
		return _mats["out:ocean_water"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.08
	m.metallic = 0.22
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = Color(0.015, 0.055, 0.070)
	m.emission_energy_multiplier = 0.20
	m.rim_enabled = true
	m.rim = 0.22
	m.rim_tint = 0.45
	_mats["out:ocean_water"] = m
	return m

func _tar_material() -> StandardMaterial3D:
	if _mats.has("out:tar"):
		return _mats["out:tar"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.016, 0.012, 0.010)
	m.roughness = 0.10
	m.metallic = 0.35
	m.emission_enabled = true
	m.emission = Color(0.30, 0.07, 0.012)
	m.emission_energy_multiplier = 0.30
	_mats["out:tar"] = m
	return m

func _out_light_color(code: int) -> Color:
	match code:
		1:
			return Color(0.68, 0.84, 1.0)
		2:
			return Color(1.0, 0.24, 0.30)
		3:
			return Color(0.24, 0.94, 1.0)
		4:
			return Color(0.72, 0.36, 1.0)
		_:
			return Color(1.0, 0.95, 0.78)

func _make_outdoor_extras(kit: String) -> void:
	if kit == "mountain":
		_make_far_ridge()
		_make_snow()
	elif kit == "abstract":
		_make_ground_skirt()
	elif kit == "suburb":
		# 郊区地面也是平的，5×5 窗口之外用一块深色底板兜住，
		# 避免雾散开时看到天空直接接在虚空上。
		_make_ground_skirt(Color(0.045, 0.055, 0.040), -0.06)
		_make_suburb_mist()
	elif kit == "field":
		# 麦田的地平线用一张暗绿色底板接住；雨按周期开关。
		_make_ground_skirt(Color(0.28, 0.31, 0.18), -1.45)
		_make_field_drizzle()
	elif kit == "city":
		# 城市地平线和郊区一样靠一块大底板兜住；颜色取沥青暗灰，
		# 站在街口看远处时不会露出一条天空接虚空的硬边。
		_make_ground_skirt(Color(0.13, 0.14, 0.15), -0.03)

func _make_field_drizzle() -> void:
	if _weather != null:
		return
	var p := CPUParticles3D.new()
	p.name = "FieldDrizzle"
	p.amount = 300
	p.lifetime = 1.5
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(24.0, 9.0, 24.0)
	p.direction = Vector3(0.16, -1.0, 0.05)
	p.spread = 4.0
	p.gravity = Vector3(0.0, -12.0, 0.0)
	p.initial_velocity_min = 9.0
	p.initial_velocity_max = 14.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	var qm := QuadMesh.new()
	qm.size = Vector2(0.012, 0.44)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.72, 0.76, 0.82, 0.30)
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.material = sm
	p.mesh = qm
	p.position = Vector3(_spawn.x, _spawn.y + 12.0, _spawn.z)
	p.emitting = false
	add_child(p)
	_weather = p

func _make_suburb_mist() -> void:
	if _mist != null:
		return
	var p := CPUParticles3D.new()
	p.name = "SuburbMist"
	p.amount = 90
	p.lifetime = 16.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(34.0, 0.7, 34.0)
	p.direction = Vector3(0.55, 0.02, 0.22)
	p.spread = 30.0
	p.gravity = Vector3(0.0, 0.0, 0.0)
	p.initial_velocity_min = 0.12
	p.initial_velocity_max = 0.42
	p.scale_amount_min = 1.6
	p.scale_amount_max = 3.4
	var qm := QuadMesh.new()
	qm.size = Vector2(7.5, 2.6)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.62, 0.68, 0.74, 0.035)
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.material = sm
	p.mesh = qm
	p.position = Vector3(_spawn.x, 1.2, _spawn.z)
	add_child(p)
	_mist = p

## 室内空气灰尘。体积雾只给出"空气有厚度"，近处灯下的灰尘还要有颗粒。
## 用 GPUParticles3D：粒子盒跟着玩家，local_coords=false 让粒子留在世界空间，
## 移动时不会像贴纸一样跟着镜头走。材质走 per-pixel 光照而不是 unshaded，
## 所以只有被灯照到的那几颗会亮，暗角里看不见，正好是"灯下的灰尘"。
func _make_dust() -> void:
	if _dust != null:
		return
	var p := GPUParticles3D.new()
	p.name = "DustMotes"
	p.amount = 220
	p.lifetime = 10.0
	p.preprocess = 5.0
	p.emitting = true
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-22.0, -4.0, -22.0), Vector3(44.0, 10.0, 44.0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(13.0, 1.8, 13.0)
	pm.direction = Vector3(0.25, -0.06, 0.12)
	pm.spread = 55.0
	pm.gravity = Vector3(0.0, -0.008, 0.0)
	pm.initial_velocity_min = 0.015
	pm.initial_velocity_max = 0.060
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	p.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.014, 0.014)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.92, 0.88, 0.76, 0.38)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	sm.roughness = 1.0
	sm.vertex_color_use_as_albedo = true
	qm.material = sm
	p.draw_pass_1 = qm
	p.position = Vector3(_spawn.x, _spawn.y + 1.4, _spawn.z)
	add_child(p)
	_dust = p

func _make_ground_skirt(col := Color(0.10, 0.035, 0.055), y := -1.6) -> void:
	if _ground_skirt != null:
		return
	_skirt_y = y
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000.0, 4000.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.96
	var mi := MeshInstance3D.new()
	mi.name = "AbstractGroundSkirt"
	mi.mesh = pm
	mi.material_override = m
	mi.position = Vector3(_spawn.x, y, _spawn.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_ground_skirt = mi

func _make_far_ridge() -> void:
	if _far_ridge != null:
		return
	var b := Geom.Builder.new()
	b.want_tangents = false
	b.want_uv = false
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.28, 0.33, 0.40)
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	b.mat = m
	var segs := 96
	var radius := 360.0
	var bottom := -180.0
	var tops: Array = []
	for i in range(segs + 1):
		var ang := TAU * float(i) / float(segs)
		# 只用于远景剪影，不参与数据哈希，sin 组合足够。
		var v := sin(ang * 3.0 + 0.7) * 0.5 + sin(ang * 7.0 + 1.9) * 0.30
		v += sin(ang * 13.0 + 0.3) * 0.18 + sin(ang * 23.0 + 2.2) * 0.08
		tops.append(52.0 + 180.0 * (0.5 + 0.5 * v))
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p00 := Vector3(cos(a0) * radius, bottom, sin(a0) * radius)
		var p10 := Vector3(cos(a1) * radius, bottom, sin(a1) * radius)
		var p01 := Vector3(cos(a0) * radius, float(tops[i]), sin(a0) * radius)
		var p11 := Vector3(cos(a1) * radius, float(tops[i + 1]), sin(a1) * radius)
		var mid := (a0 + a1) * 0.5
		b.quad(p00, p01, p11, p10, -Vector3(cos(mid), 0.0, sin(mid)))
	var mi := b.build(m)
	mi.name = "FarRidge"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_far_ridge = mi
	_far_ridge.global_position = Vector3(_spawn.x, 0.0, _spawn.z)

func _make_snow() -> void:
	if _weather != null:
		return
	var p := CPUParticles3D.new()
	p.name = "SummitSnow"
	p.amount = 420
	p.lifetime = 3.5
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(34.0, 12.0, 34.0)
	p.direction = Vector3(-1.1, -0.75, 0.3)
	p.spread = 18.0
	p.gravity = Vector3(0.0, -9.8, 0.0)
	p.initial_velocity_min = 10.0
	p.initial_velocity_max = 19.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var qm := QuadMesh.new()
	qm.size = Vector2(0.11, 0.11)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.92, 0.96, 1.0, 0.85)
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	qm.material = sm
	p.mesh = qm
	p.position = Vector3(_spawn.x, _spawn.y + 14.0, _spawn.z)
	add_child(p)
	_weather = p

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
			# 自由端倒角，接竖墙的那一端保持直角——L 角两边都倒的话，
			# 两个倒角面接不上，墙角会露出一个两厘米的洞。
			_wall_solid(wb, minb, maxb,
				not _wall_v_at(data, x, z), not _wall_v_at(data, x2 + 1, z), true, true)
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
			_wall_solid(wb, minb, maxb, true, true,
				not _wall_h_at(data, x, z), not _wall_h_at(data, x, z2 + 1))
			_trim_v(tb, float(x) * cell, float(z) * cell, float(z2 + 1) * cell, H)
			z = z2 + 1

## 墙角的倒角宽度。真实墙角的抹灰是有一点圆的，纯 90° 直角在灯下会拉出
## 一条刀切一样的明暗分界，整面墙看起来像纸板拼的。2.4 厘米够让高光在
## 转角处铺开一条窄带，又不至于把 30 厘米厚的墙削成一根柱子。
const WALL_CHAMFER := 0.024

## 这一段墙的某一端有没有竖墙。有就是 L/T 接，不能倒角。
func _wall_v_at(data, x: int, z: int) -> bool:
	if x < 0 or x > Grid.CHUNK_CELLS or z < 0 or z >= Grid.CHUNK_CELLS:
		return true
	return data.walls_v[x * Grid.CHUNK_CELLS + z] != 0

## 这一段墙的某一端有没有横墙。
func _wall_h_at(data, x: int, z: int) -> bool:
	if x < 0 or x >= Grid.CHUNK_CELLS or z < 0 or z > Grid.CHUNK_CELLS:
		return true
	return data.walls_h[z * Grid.CHUNK_CELLS + x] != 0

## 一段墙：四面 + 四条竖直棱上的 45° 倒角（顶底面不建，墙顶压在吊顶下面）。
## chx0/chx1 是 x 两端要不要倒角，chz0/chz1 是 z 两端。横墙给 (ch0, ch1, true, true)，
## 竖墙给 (true, true, ch0, ch1)——端面那两条棱永远要倒，沿墙方向那两端看接不接墙。
func _wall_solid(b: Geom.Builder, minb: Vector3, maxb: Vector3,
		chx0: bool, chx1: bool, chz0: bool, chz1: bool) -> void:
	var x0 := minb.x
	var y0 := minb.y
	var z0 := minb.z
	var x1 := maxb.x
	var y1 := maxb.y
	var z1 := maxb.z
	var c := WALL_CHAMFER
	var ax0 := x0 + (c if chx0 else 0.0)
	var ax1 := x1 - (c if chx1 else 0.0)
	var az0 := z0 + (c if chz0 else 0.0)
	var az1 := z1 - (c if chz1 else 0.0)
	# 四个大面，倒了角的边各缩进一个倒角宽
	b.quad(Vector3(ax0, y0, z0), Vector3(ax1, y0, z0),
		Vector3(ax1, y1, z0), Vector3(ax0, y1, z0), Vector3(0, 0, -1))
	b.quad(Vector3(ax1, y0, z1), Vector3(ax0, y0, z1),
		Vector3(ax0, y1, z1), Vector3(ax1, y1, z1), Vector3(0, 0, 1))
	b.quad(Vector3(x0, y0, az1), Vector3(x0, y0, az0),
		Vector3(x0, y1, az0), Vector3(x0, y1, az1), Vector3(-1, 0, 0))
	b.quad(Vector3(x1, y0, az0), Vector3(x1, y0, az1),
		Vector3(x1, y1, az1), Vector3(x1, y1, az0), Vector3(1, 0, 0))
	# 四条竖直棱的斜面。法线是 45°，光照在转角上会有一条窄窄的过渡，
	# 而不是从一个面直接跳到另一个面。
	if chx0 and chz0:
		b.quad(Vector3(x0, y0, z0 + c), Vector3(x0 + c, y0, z0),
			Vector3(x0 + c, y1, z0), Vector3(x0, y1, z0 + c),
			Vector3(-1, 0, -1).normalized())
	if chx0 and chz1:
		b.quad(Vector3(x0 + c, y0, z1), Vector3(x0, y0, z1 - c),
			Vector3(x0, y1, z1 - c), Vector3(x0 + c, y1, z1),
			Vector3(-1, 0, 1).normalized())
	if chx1 and chz0:
		b.quad(Vector3(x1 - c, y0, z0), Vector3(x1, y0, z0 + c),
			Vector3(x1, y1, z0 + c), Vector3(x1 - c, y1, z0),
			Vector3(1, 0, -1).normalized())
	if chx1 and chz1:
		b.quad(Vector3(x1, y0, z1 - c), Vector3(x1 - c, y0, z1),
			Vector3(x1 - c, y1, z1), Vector3(x1, y1, z1 - c),
			Vector3(1, 0, 1).normalized())

## 墙裙压条的高度和厚度。1.05 米是办公空间的常规做法：踢脚线到腰线一段、
## 腰线到吊顶一段，一整面 33 米长的平墙被切成上下两截，近看才有尺度。
const RAIL_Y := 1.03
## 旅馆腰线更高（1.28 米）。同样由 _populate 按层改写。
const RAIL_H := 0.075
const RAIL_OUT := 0.028

func _trim_h(tb: Geom.Builder, x0: float, x1: float, z: float, H: float) -> void:
	# 一条踢脚线包住墙的两面（比原来两条薄片省一半顶点）。
	tb.box(Vector3(x0, 0, z - WALL_T * 0.5 - 0.020), Vector3(x1, 0.12, z + WALL_T * 0.5 + 0.020))
	# 墙裙：踢脚顶到腰线之间贴一层 1.2 厘米厚的木饰面，两面都贴。
	if _wainscot and _bsc != null:
		_bsc.box(Vector3(x0, 0.12, z - WALL_T * 0.5 - 0.012),
			Vector3(x1, _rail_y, z + WALL_T * 0.5 + 0.012))
		_hotel_decor_h(x0, x1, z)
	# 墙裙压条：一条横贯整面墙的细线，上下各留一点阴影
	tb.box(Vector3(x0, _rail_y, z - WALL_T * 0.5 - RAIL_OUT),
		Vector3(x1, _rail_y + RAIL_H, z + WALL_T * 0.5 + RAIL_OUT))
	# 腰线顶压一道黄铜：酒红壁纸配深胡桃木墙裙时，中间那条线是唯一的
	# 金属高光，整面墙的"华丽"就靠它。
	if _brb != null:
		_brb.box(Vector3(x0, _rail_y + RAIL_H, z - WALL_T * 0.5 - RAIL_OUT - 0.005),
			Vector3(x1, _rail_y + RAIL_H + 0.014, z + WALL_T * 0.5 + RAIL_OUT + 0.005))
	# 顶角线：墙顶和吊顶之间那道 90° 硬缝是"折角太尖"最明显的一处，
	# 一条 7 厘米的收边把硬缝变成两级台阶，掠射角下不再是一条刀线。
	tb.box(Vector3(x0, H - 0.07, z - WALL_T * 0.5 - 0.030),
		Vector3(x1, H, z + WALL_T * 0.5 + 0.030))
	if _brb != null:
		_brb.box(Vector3(x0, H - 0.105, z - WALL_T * 0.5 - 0.034),
			Vector3(x1, H - 0.07, z + WALL_T * 0.5 + 0.034))

func _trim_v(tb: Geom.Builder, x: float, z0: float, z1: float, H: float) -> void:
	tb.box(Vector3(x - WALL_T * 0.5 - 0.020, 0, z0), Vector3(x + WALL_T * 0.5 + 0.020, 0.12, z1))
	if _wainscot and _bsc != null:
		_bsc.box(Vector3(x - WALL_T * 0.5 - 0.012, 0.12, z0),
			Vector3(x + WALL_T * 0.5 + 0.012, _rail_y, z1))
		_hotel_decor_v(x, z0, z1)
	tb.box(Vector3(x - WALL_T * 0.5 - RAIL_OUT, _rail_y, z0),
		Vector3(x + WALL_T * 0.5 + RAIL_OUT, _rail_y + RAIL_H, z1))
	if _brb != null:
		_brb.box(Vector3(x - WALL_T * 0.5 - RAIL_OUT - 0.005, _rail_y + RAIL_H, z0),
			Vector3(x + WALL_T * 0.5 + RAIL_OUT + 0.005, _rail_y + RAIL_H + 0.014, z1))
	tb.box(Vector3(x - WALL_T * 0.5 - 0.030, H - 0.07, z0),
		Vector3(x + WALL_T * 0.5 + 0.030, H, z1))
	if _brb != null:
		_brb.box(Vector3(x - WALL_T * 0.5 - 0.034, H - 0.105, z0),
			Vector3(x + WALL_T * 0.5 + 0.034, H - 0.07, z1))

## 大堂吊灯：顶盘 + 吊杆 + 两层铜环 + 环上灯球 + 中心吊坠。
## 走廊的荧光灯盘是 1.32×0.68 的白方块，在 3.2 米层高下还凑合；
## 大堂要撑起"1930 年代酒店"的印象，顶上得是铜架加一圈灯泡。
## 最底端离地约 2 米，不会挡到玩家的视线。
func _chandelier(cb: Geom.Builder, gb: Geom.Builder, top: Vector3) -> void:
	var y := top.y
	# 吊杆按层高伸缩：4.8 米层高下，灯体最低点落在 3.05 米，
	# 玩家抬头能看到整盏灯，而不是一个小铜点挂在天上。
	var k := clampf((y - 3.05) / 0.78, 1.0, 2.8)
	# 总垂深 0.76 米。之前吊到 1.30 米，3.1 米的层高一挂，
	# 最低点正好在玩家眼睛高度 —— 站到大堂正中，整盏灯糊满下半屏。
	# 顶盘 + 吊杆
	cb.box(Vector3(top.x - 0.22, y - 0.07, top.z - 0.22),
		Vector3(top.x + 0.22, y, top.z + 0.22))
	cb.box(Vector3(top.x - 0.032, y - 0.44 * k, top.z - 0.032),
		Vector3(top.x + 0.032, y - 0.06, top.z + 0.032))
	# 两层铜环：12 段短条拼一圈，远看是圆的，近看有分段的金属感
	for spec in [[0.98, 0.48, 0.080], [0.68, 0.62, 0.062]]:
		var rad: float = spec[0]
		var ry: float = y - float(spec[1]) * k
		var th: float = spec[2]
		var seg := 12
		var seg_len := TAU * rad / float(seg) * 1.10
		for i in range(seg):
			var a := TAU * float(i) / float(seg)
			var c := Vector3(top.x + cos(a) * rad, ry, top.z + sin(a) * rad)
			cb.box_rot(c, Vector3(seg_len, th, 0.05), -a - PI * 0.5)
		# 环上的灯球：发光方块压在环下沿
		for i in range(8):
			var a2 := TAU * float(i) / 8.0
			var p := Vector3(top.x + cos(a2) * rad, ry - 0.05, top.z + sin(a2) * rad)
			gb.box(p + Vector3(-0.038, -0.065, -0.038), p + Vector3(0.038, 0.018, 0.038))
	# 中心吊坠
	cb.box(Vector3(top.x - 0.05, y - 0.72 * k, top.z - 0.05),
		Vector3(top.x + 0.05, y - 0.56 * k, top.z + 0.05))
	gb.box(Vector3(top.x - 0.068, y - 0.78 * k, top.z - 0.068),
		Vector3(top.x + 0.068, y - 0.70 * k, top.z + 0.068))

## 旅馆走廊吸顶灯：铜底盘 + 短吊杆 + 一圈小铜环 + 四个灯球。
## 荧光灯盘是办公室的东西；1930 年代旅馆走廊挂的是这种小吊灯。
func _hotel_pendant(cb: Geom.Builder, gb: Geom.Builder, top: Vector3) -> void:
	var y := top.y
	# 吊杆按层高伸缩，灯体最低点落在 2.75 米。
	var k := clampf((y - 2.75) / 0.46, 1.0, 4.0)
	cb.box(Vector3(top.x - 0.13, y - 0.05, top.z - 0.13),
		Vector3(top.x + 0.13, y, top.z + 0.13))
	cb.box(Vector3(top.x - 0.022, y - 0.30 * k, top.z - 0.022),
		Vector3(top.x + 0.022, y - 0.05, top.z + 0.022))
	var rad := 0.24
	var ry := y - 0.34 * k
	var seg := 10
	var seg_len := TAU * rad / float(seg) * 1.10
	for i in range(seg):
		var a := TAU * float(i) / float(seg)
		var c := Vector3(top.x + cos(a) * rad, ry, top.z + sin(a) * rad)
		cb.box_rot(c, Vector3(seg_len, 0.045, 0.035), -a - PI * 0.5)
	for i in range(4):
		var a2 := TAU * float(i) / 4.0 + PI * 0.25
		var p := Vector3(top.x + cos(a2) * rad, ry - 0.03, top.z + sin(a2) * rad)
		gb.box(p + Vector3(-0.032, -0.055, -0.032), p + Vector3(0.032, 0.012, 0.032))
	gb.box(Vector3(top.x - 0.045, ry - 0.12, top.z - 0.045),
		Vector3(top.x + 0.045, ry - 0.03, top.z + 0.045))

## 旅馆墙面装饰：两扇门之间那截墙（正好是 _trim_h/_trim_v 处理的一个墙段）
## 挂一幅画或一盏壁灯。门洞是独立墙段，所以不会把画挂到门上。
## 用墙段中点做哈希，同一个世界位置永远得到同一种装饰。
func _hotel_decor_h(x0: float, x1: float, z: float) -> void:
	var span := x1 - x0
	if span < 1.8:
		return
	var count := maxi(1, int(span / 3.6))
	for i in range(count):
		var mid := x0 + span * (float(i) + 0.5) / float(count)
		var pick := int(absf(mid * 3.1 + z * 7.7)) % 5
		if pick >= 4:
			continue
		if pick <= 1:
			_hotel_picture(Vector3(mid, 0.0, z), 0)
		else:
			_hotel_sconce(Vector3(mid, 0.0, z), 0)

func _hotel_decor_v(x: float, z0: float, z1: float) -> void:
	var span := z1 - z0
	if span < 1.8:
		return
	var count := maxi(1, int(span / 3.6))
	for i in range(count):
		var mid := z0 + span * (float(i) + 0.5) / float(count)
		var pick := int(absf(x * 5.3 + mid * 2.9)) % 5
		if pick >= 4:
			continue
		if pick <= 1:
			_hotel_picture(Vector3(x, 0.0, mid), 1)
		else:
			_hotel_sconce(Vector3(x, 0.0, mid), 1)

## 挂画：深木框 + 亚麻画布，墙的两面各一幅。
## axis 0 = 横墙（面朝 ±z），1 = 竖墙（面朝 ±x）。
func _hotel_picture(p: Vector3, axis: int) -> void:
	# 0.78×0.60 是走廊尺寸，挂进 16 米见方的大堂就是一粒邮票。
	# 大堂用 1.15×0.85，卡纸和画面的边距同时收窄，让油画本身占更多面积。
	var w := 1.15
	var h := 0.85
	# 挂在 2.46 米：书柜高 2 米，画心压在 2.1 米时下缘会切进柜顶，
	# 读成"画被柜子挡住半截"。抬高之后柜顶和画框之间留出几厘米。
	var cy := 2.46
	var half := WALL_T * 0.5
	# 三层：胡桃木框 → 奶白卡纸 → 画面。只有画框加一块深色画面时，
	# 远处看就是一个空相框；加一层卡纸才读得出"挂了一幅画"。
	for s in [-1.0, 1.0]:
		var f0 := minf(s * half, s * (half + 0.024))
		var f1 := maxf(s * half, s * (half + 0.024))
		var m0 := minf(s * (half + 0.024), s * (half + 0.030))
		var m1 := maxf(s * (half + 0.024), s * (half + 0.030))
		var c0 := minf(s * (half + 0.030), s * (half + 0.036))
		var c1 := maxf(s * (half + 0.030), s * (half + 0.036))
		if axis == 0:
			_bsc.box(Vector3(p.x - w * 0.5, cy - h * 0.5, p.z + f0),
				Vector3(p.x + w * 0.5, cy + h * 0.5, p.z + f1))
			_mvb.box(Vector3(p.x - w * 0.470, cy - h * 0.470, p.z + m0),
				Vector3(p.x + w * 0.470, cy + h * 0.470, p.z + m1))
			_cvb.box(Vector3(p.x - w * 0.440, cy - h * 0.440, p.z + c0),
				Vector3(p.x + w * 0.440, cy + h * 0.440, p.z + c1))
		else:
			_bsc.box(Vector3(p.x + f0, cy - h * 0.5, p.z - w * 0.5),
				Vector3(p.x + f1, cy + h * 0.5, p.z + w * 0.5))
			_mvb.box(Vector3(p.x + m0, cy - h * 0.470, p.z - w * 0.470),
				Vector3(p.x + m1, cy + h * 0.470, p.z + w * 0.470))
			_cvb.box(Vector3(p.x + c0, cy - h * 0.440, p.z - w * 0.440),
				Vector3(p.x + c1, cy + h * 0.440, p.z + w * 0.440))

## 壁灯：铜背板 + 铜托臂 + 铜灯罩，罩口朝上。罩里只留一条细发光缝。
## 灯罩本身不能上 bulb 材质——unshaded + emission 从任何角度都是纯白方片，
## 远看像墙上贴了一块白纸。真正的照明由 sconce 光源给。
func _hotel_sconce(p: Vector3, axis: int) -> void:
	var bm: Geom.Builder = _brb if _brb != null else _bsc
	if bm == null:
		return
	var half := WALL_T * 0.5
	for s in [-1.0, 1.0]:
		var b0 := minf(s * half, s * (half + 0.020))
		var b1 := maxf(s * half, s * (half + 0.020))
		var a0 := minf(s * half, s * (half + 0.105))
		var a1 := maxf(s * half, s * (half + 0.105))
		var s0 := minf(s * (half + 0.048), s * (half + 0.168))
		var s1 := maxf(s * (half + 0.048), s * (half + 0.168))
		var e0 := minf(s * (half + 0.072), s * (half + 0.144))
		var e1 := maxf(s * (half + 0.072), s * (half + 0.144))
		if axis == 0:
			bm.box(Vector3(p.x - 0.048, 2.10, p.z + b0),
				Vector3(p.x + 0.048, 2.27, p.z + b1))
			bm.box(Vector3(p.x - 0.015, 2.17, p.z + a0),
				Vector3(p.x + 0.015, 2.21, p.z + a1))
			bm.box(Vector3(p.x - 0.055, 2.27, p.z + s0),
				Vector3(p.x + 0.055, 2.37, p.z + s1))
			bm.box(Vector3(p.x - 0.078, 2.37, p.z + s0),
				Vector3(p.x + 0.078, 2.415, p.z + s1))
			_glow.box(Vector3(p.x - 0.060, 2.416, p.z + e0),
				Vector3(p.x + 0.060, 2.432, p.z + e1))
		else:
			bm.box(Vector3(p.x + b0, 2.10, p.z - 0.048),
				Vector3(p.x + b1, 2.27, p.z + 0.048))
			bm.box(Vector3(p.x + a0, 2.17, p.z - 0.015),
				Vector3(p.x + a1, 2.21, p.z + 0.015))
			bm.box(Vector3(p.x + s0, 2.27, p.z - 0.055),
				Vector3(p.x + s1, 2.37, p.z + 0.055))
			bm.box(Vector3(p.x + s0, 2.37, p.z - 0.078),
				Vector3(p.x + s1, 2.415, p.z + 0.078))
			_glow.box(Vector3(p.x + e0, 2.416, p.z - 0.060),
				Vector3(p.x + e1, 2.432, p.z + 0.060))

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
		_trim_h(tb, pier_l.x, pier_l_end.x, zc, H)
	var pier_r := Vector3(xc + half, 0, zc - WALL_T * 0.5)
	var pier_r_end := Vector3(x1, H, zc + WALL_T * 0.5)
	if pier_r_end.x - pier_r.x > 0.02:
		wb.box(pier_r, pier_r_end, SIDE_FACES)
		_trim_h(tb, pier_r.x, pier_r_end.x, zc, H)
	var lint := Vector3(xc - half, _door_h, zc - WALL_T * 0.5)
	var lint_end := Vector3(xc + half, H, zc + WALL_T * 0.5)
	wb.box(lint, lint_end)
	# 门框/拱边：深色木条，视觉上把门洞从墙里"抠"出来。
	tb.box(Vector3(xc - half - 0.055, 0, zc - WALL_T * 0.5 - 0.018),
		Vector3(xc - half, _door_h + 0.05, zc - WALL_T * 0.5))
	tb.box(Vector3(xc - half - 0.055, 0, zc + WALL_T * 0.5),
		Vector3(xc - half, _door_h + 0.05, zc + WALL_T * 0.5 + 0.018))
	tb.box(Vector3(xc + half, 0, zc - WALL_T * 0.5 - 0.018),
		Vector3(xc + half + 0.055, _door_h + 0.05, zc - WALL_T * 0.5))
	tb.box(Vector3(xc + half, 0, zc + WALL_T * 0.5),
		Vector3(xc + half + 0.055, _door_h + 0.05, zc + WALL_T * 0.5 + 0.018))
	tb.box(Vector3(xc - half - 0.055, _door_h, zc - WALL_T * 0.5 - 0.018),
		Vector3(xc + half + 0.055, _door_h + 0.06, zc + WALL_T * 0.5 + 0.018))
	if style == 1:
		_add_door_leaf(holder, Vector3(xc - half + 0.03, 0, zc), true, 1.0)
	elif style == 3:
		# 旅馆客房门：基本关着，只留一条缝。开着的门在大堂里像工地。
		_add_door_leaf(holder, Vector3(xc - half + 0.03, 0, zc), true, 0.13)
		if _brb != null:
			# 门牌：门楣上方一块黄铜小牌，正反两面都挂。
			for f: float in [-1.0, 1.0]:
				var z0 := zc + f * WALL_T * 0.5
				var z1 := z0 + f * 0.014
				_brb.box(Vector3(xc - 0.135, _door_h + 0.10, minf(z0, z1)),
						Vector3(xc + 0.135, _door_h + 0.26, maxf(z0, z1)))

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
		_trim_v(tb, xc, pier_a.z, pier_a_end.z, H)
	var pier_b := Vector3(xc - WALL_T * 0.5, 0, zc + half)
	var pier_b_end := Vector3(xc + WALL_T * 0.5, H, z1)
	if pier_b_end.z - pier_b.z > 0.02:
		wb.box(pier_b, pier_b_end, SIDE_FACES)
		_trim_v(tb, xc, pier_b.z, pier_b_end.z, H)
	var lint := Vector3(xc - WALL_T * 0.5, _door_h, zc - half)
	var lint_end := Vector3(xc + WALL_T * 0.5, H, zc + half)
	wb.box(lint, lint_end)
	tb.box(Vector3(xc - WALL_T * 0.5 - 0.018, 0, zc - half - 0.055),
		Vector3(xc - WALL_T * 0.5, _door_h + 0.05, zc - half))
	tb.box(Vector3(xc - WALL_T * 0.5 - 0.018, 0, zc + half),
		Vector3(xc - WALL_T * 0.5, _door_h + 0.05, zc + half + 0.055))
	tb.box(Vector3(xc + WALL_T * 0.5, 0, zc - half - 0.055),
		Vector3(xc + WALL_T * 0.5 + 0.018, _door_h + 0.05, zc - half))
	tb.box(Vector3(xc + WALL_T * 0.5, 0, zc + half),
		Vector3(xc + WALL_T * 0.5 + 0.018, _door_h + 0.05, zc + half + 0.055))
	tb.box(Vector3(xc - WALL_T * 0.5 - 0.018, _door_h, zc - half - 0.055),
		Vector3(xc + WALL_T * 0.5 + 0.018, _door_h + 0.06, zc + half + 0.055))
	if style == 1:
		_add_door_leaf(holder, Vector3(xc, 0, zc - half + 0.03), false, 1.0)
	elif style == 3:
		_add_door_leaf(holder, Vector3(xc, 0, zc - half + 0.03), false, 0.13)
		if _brb != null:
			for f: float in [-1.0, 1.0]:
				var x0 := xc + f * WALL_T * 0.5
				var x1 := x0 + f * 0.014
				_brb.box(Vector3(minf(x0, x1), _door_h + 0.10, zc - 0.135),
						Vector3(maxf(x0, x1), _door_h + 0.26, zc + 0.135))

func _add_door_leaf(parent: Node3D, hinge: Vector3, along_x: bool, open_ratio: float) -> void:
	var pivot := Node3D.new()
	pivot.position = hinge
	parent.add_child(pivot)
	var W := DOOR_W - 0.08
	var Hh := _door_h - 0.08
	var T := 0.050
	# 门扇统一在局部坐标里沿 +x 展开、厚度在 z；竖墙上的门把整块
	# 网格绕 y 转 -90°（+x 映射到 +z）。旧版按墙向分别写尺寸，
	# 竖墙门扇正面朝走廊，从侧面看只剩一条竖线。
	var b := Geom.Builder.new()
	b.mat = _mats["door"]
	b.want_tangents = false
	b.box(Vector3(0, 0, -T * 0.5), Vector3(W, Hh, T * 0.5))
	# 门板线脚：上下两块凸起的矩形框，正反两面都做。
	# 平板上只有一块深色矩形时，4 米格子里认不出是门板。
	for f: float in [-1.0, 1.0]:
		var zf := f * T * 0.5
		var zp := zf + f * 0.012
		var zmin := minf(zf, zp)
		var zmax := maxf(zf, zp)
		for yr in [[0.055, 0.455], [0.545, 0.935]]:
			var x0 := W * 0.13
			var x1 := W * 0.87
			var y0 := Hh * float(yr[0])
			var y1 := Hh * float(yr[1])
			var m := 0.042
			b.box(Vector3(x0, y0, zmin), Vector3(x1, y0 + m, zmax))
			b.box(Vector3(x0, y1 - m, zmin), Vector3(x1, y1, zmax))
			b.box(Vector3(x0, y0 + m, zmin), Vector3(x0 + m, y1 - m, zmax))
			b.box(Vector3(x1 - m, y0 + m, zmin), Vector3(x1, y1 - m, zmax))
	var leaf: MeshInstance3D = b.build(b.mat)
	leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if not along_x:
		leaf.rotation.y = -PI * 0.5
	pivot.add_child(leaf)
	# 黄铜把手：门锁面板 + 横向握把，两面各一套。
	if _mats.has("brass"):
		var kb := Geom.Builder.new()
		kb.mat = _mats["brass"]
		kb.want_tangents = false
		for f2: float in [-1.0, 1.0]:
			var za := f2 * T * 0.5
			var zb := f2 * (T * 0.5 + 0.022)
			kb.box(Vector3(W - 0.215, 0.96, minf(za, zb)),
					Vector3(W - 0.115, 1.16, maxf(za, zb)))
			var zc2 := f2 * (T * 0.5 + 0.075)
			kb.box(Vector3(W - 0.195, 1.025, minf(zb, zc2)),
					Vector3(W - 0.155, 1.075, maxf(zb, zc2)))
		var knob: MeshInstance3D = kb.build(kb.mat)
		knob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if not along_x:
			knob.rotation.y = -PI * 0.5
		pivot.add_child(knob)
	# 开启方向：横墙往 -x 摆，竖墙往 +x 摆，都朝走廊一侧半开。
	pivot.rotation.y = -1.15 * open_ratio if along_x else 1.15 * open_ratio

func _build_structures(wb: Geom.Builder, tb: Geom.Builder,
		holder: Node3D, data, cell: float, H: float) -> void:
	var steel := Geom.Builder.new()
	steel.mat = _mats["steel"]
	steel.want_tangents = false
	var card := Geom.Builder.new()
	card.mat = _mats["cardboard"]
	card.want_tangents = false
	var pipe := Geom.Builder.new()
	pipe.mat = _mats["pipe"]
	pipe.want_tangents = false
	var part := Geom.Builder.new()
	part.mat = _mats["partition"]
	part.want_tangents = false
	# 门洞木套单独一个 builder：用门扇材质，深胡桃木的成品色，
	# 不用 trim 的原木贴图——3.15 米高的柱子会把地板纹理拉成一块生木板。
	var pob := Geom.Builder.new()
	pob.mat = _mats.get("door", _mats["trim"])
	pob.want_tangents = false
	var blockers: Array = []
	for st in data.structures:
		var kind := str(st.get("type", ""))
		if kind == "pillar":
			var px := (float(int(st.get("x", 0))) + 0.5) * cell
			var pz := (float(int(st.get("z", 0))) + 0.5) * cell
			var minb := Vector3(px - 0.26, 0, pz - 0.26)
			var maxb := Vector3(px + 0.26, H, pz + 0.26)
			wb.box(minb, maxb)
			tb.box(Vector3(px - 0.30, 0, pz - 0.30), Vector3(px + 0.30, 0.14, pz + 0.30))
			# 旅馆方柱：下段包深色胡桃木饰面，柱腰一圈木线脚。
			# 光秃秃的水泥方柱放大堂里像地下车库的承重柱。
			if _bsc != null:
				_bsc.box(Vector3(px - 0.285, 0.14, pz - 0.285),
						Vector3(px + 0.285, _rail_y, pz + 0.285))
				tb.box(Vector3(px - 0.312, _rail_y - 0.035, pz - 0.312),
						Vector3(px + 0.312, _rail_y + 0.035, pz + 0.312))
				tb.box(Vector3(px - 0.312, 0.10, pz - 0.312),
						Vector3(px + 0.312, 0.16, pz + 0.312))
		elif kind == "stair":
			# 大堂大楼梯：4 米宽一跑直上，12 级到 2.28 米。
			# 1930 年代旅馆的大楼梯是浅色石材踏步 + 深胡桃木梯身和裙板 +
			# 黄铜扶手。侧面必须能看出阶梯，实心一块斜墙就成了地堡。
			# 顶端高度压在 2.28 米：楼梯顶要接一个够高的黑门洞（2.28~4.8），
			# 玩家站在最后一级上净高 2.5 米，能直着身子看进洞里。
			var stx := float(int(st.get("x", 0))) * cell
			var stw := float(int(st.get("axis", 2))) * cell
			var stz0 := float(int(st.get("z", 0))) * cell
			var up := int(st.get("value", 1)) == 1
			var sdir := 1.0 if up else -1.0
			# down 时楼梯要从格子的远端起步向墙走，否则整跑会埋进实心墙格。
			var stz := stz0 if up else stz0 + cell
			var n := 12
			var top_h := 2.28
			var run := cell / float(n)
			var rh := top_h / float(n)
			var sw := 4.0
			var sx0 := stx + (stw - sw) * 0.5
			var sx1 := sx0 + sw
			var stm := Geom.Builder.new()
			# 梯身和墙裙同一种深胡桃木：wood 贴图染浅棕在竖直大面上
			# 会读成红砖墙，深一号的木色才像木楼梯。
			stm.mat = _mats.get("wainscot", _mats.get("door", _mats["trim"]))
			stm.want_tangents = false
			var trm := Geom.Builder.new()
			# 踏步面单独一个中性石材材质：复用吊顶的米色壁纸会在吊灯下过曝，
			# 整段楼梯白成一片，只剩踏面边缘的阴影线。
			trm.mat = _mats.get("step", _mats["ceil"])
			trm.want_tangents = false
			for i in range(n):
				var q0 := stz + sdir * float(i) * run
				var q1 := stz + sdir * float(i + 1) * run
				var qy := float(i + 1) * rh
				# 梯身：深胡桃木实心
				stm.box(Vector3(sx0, 0.0, minf(q0, q1)),
					Vector3(sx1, qy, maxf(q0, q1)))
				# 踏面：浅色石材，前缘略微出挑，压出阴影线
				trm.box(Vector3(sx0 - 0.02, qy, minf(q0, q1) - 0.03 * sdir),
					Vector3(sx1 + 0.02, qy + 0.035, maxf(q0, q1)))
				# 两侧：踏步侧边收边 + 通透的黄铜栏杆。
				# 裙板一路堆到 0.94 米会变成两堵夹住楼梯的实心墙，
				# 大楼梯要的是细杆栏杆，不是砖砌神坛。
				for sxx: float in [sx0, sx1]:
					stm.box(Vector3(sxx - 0.035, qy - 0.02, minf(q0, q1)),
						Vector3(sxx + 0.035, qy + 0.10, maxf(q0, q1)))
					# 立柱每四级一根，撑住扶手
					if i % 4 == 0:
						stm.box(Vector3(sxx - 0.028, qy,
								minf(q0, q1) + 0.03 * sdir),
							Vector3(sxx + 0.028, qy + 0.90,
								maxf(q0, q1) - 0.03 * sdir))
			# 扶手单独按 48 段细分。跟 12 级踏步一起走，每级一段、
			# 高差 19 厘米，读出来就是一串方块；48 段的高差不到 5 厘米，
			# 远看才是一条连续的斜杆。box_rot 只能绕 Y 轴转，做不出斜面，
			# 细分是这里唯一不写 quad 的办法。
			if _brb != null:
				var rn := 48
				var rrun := cell / float(rn)
				var rrh := top_h / float(rn)
				for i in range(rn):
					var f0 := stz + sdir * float(i) * rrun
					var f1 := stz + sdir * float(i + 1) * rrun
					var fy := float(i + 1) * rrh
					for sxx: float in [sx0, sx1]:
						_brb.box(Vector3(sxx - 0.030, fy + 0.86, minf(f0, f1)),
							Vector3(sxx + 0.030, fy + 0.94 + rrh, maxf(f0, f1)))
			# 起步柱：两根方柱 + 黄铜柱头。0.22 米见方就够，
			# 0.28 米在大堂里读成两根石墩。
			for sx3: float in [sx0, sx1]:
				stm.box(Vector3(sx3 - 0.11, 0.0, stz - 0.03 * sdir),
					Vector3(sx3 + 0.11, 1.02, stz + 0.26 * sdir))
				if _brb != null:
					_brb.box(Vector3(sx3 - 0.135, 1.02, stz - 0.06 * sdir),
						Vector3(sx3 + 0.135, 1.13, stz + 0.29 * sdir))
			# 梯井口：楼梯顶端墙上的黑洞，加胡桃木门套。
			# 3.2 米宽、2.5 米高，读作通往楼上的门洞。
			var wallz := stz + sdir * cell
			var hx0 := sx0 + 0.4
			var hx1 := sx1 - 0.4
			var hb2 := Geom.Builder.new()
			hb2.mat = _mats["hole"]
			hb2.want_tangents = false
			hb2.box(Vector3(hx0, top_h, wallz - 0.03 * sdir),
				Vector3(hx1, 4.80, wallz + 0.03 * sdir))
			_add_builder(holder, hb2)
			var frm := Geom.Builder.new()
			frm.mat = _mats.get("wainscot", _mats.get("door", _mats["trim"]))
			frm.want_tangents = false
			for fx: float in [hx0, hx1]:
				frm.box(Vector3(fx - 0.12, top_h, wallz - 0.10 * sdir),
					Vector3(fx + 0.12, 4.80, wallz + 0.10 * sdir))
			frm.box(Vector3(hx0 - 0.12, 4.58, wallz - 0.10 * sdir),
				Vector3(hx1 + 0.12, 4.80, wallz + 0.10 * sdir))
			_add_builder(holder, frm)
			_add_builder(holder, stm)
			_add_builder(holder, trm)
			# 碰撞：正中一块斜面（30 度在 floor_max_angle 之内），
			# 两侧各一块竖墙，防止玩家从侧面走进实心梯身。
			var slen := sqrt(cell * cell + top_h * top_h)
			var sang := atan2(top_h, cell)
			blockers.append({
				"center": Vector3(sx0 + sw * 0.5, top_h * 0.5,
					stz + sdir * cell * 0.5),
				"size": Vector3(sw, 0.24, slen),
				"rot": Vector3(-sang * sdir, 0.0, 0.0),
			})
			for sx4: float in [sx0, sx1]:
				blockers.append({
					"center": Vector3(sx4, top_h * 0.5, stz + sdir * cell * 0.5),
					"size": Vector3(0.18, top_h, cell),
				})
		elif kind == "portal":
			# 木套门洞：过梁用墙材、两侧用胡桃木壁柱，柱头柱脚各压一道黄铜。
			var pax := int(st.get("axis", 0))
			var px := int(st.get("x", 0))
			var pz := int(st.get("z", 0))
			var ph := 3.15
			var pw := 0.16
			var pout := 0.026
			if pax == 0:
				var pzc := float(pz) * cell
				var px0 := float(px) * cell
				var px1 := float(px + 1) * cell
				wb.box(Vector3(px0, ph, pzc - WALL_T * 0.5),
					Vector3(px1, H, pzc + WALL_T * 0.5))
				for ex in [px0, px1]:
					pob.box(Vector3(ex - pw, 0, pzc - WALL_T * 0.5 - pout),
						Vector3(ex + pw, ph, pzc + WALL_T * 0.5 + pout))
					if _brb != null:
						_brb.box(Vector3(ex - pw - 0.006, ph - 0.10,
								pzc - WALL_T * 0.5 - pout - 0.006),
							Vector3(ex + pw + 0.006, ph,
								pzc + WALL_T * 0.5 + pout + 0.006))
						_brb.box(Vector3(ex - pw - 0.006, 0.16,
								pzc - WALL_T * 0.5 - pout - 0.006),
							Vector3(ex + pw + 0.006, 0.24,
								pzc + WALL_T * 0.5 + pout + 0.006))
				pob.box(Vector3(px0, ph, pzc - WALL_T * 0.5 - pout),
					Vector3(px1, ph + 0.20, pzc + WALL_T * 0.5 + pout))
				if _brb != null:
					_brb.box(Vector3(px0, ph + 0.20, pzc - WALL_T * 0.5 - pout - 0.004),
						Vector3(px1, ph + 0.25, pzc + WALL_T * 0.5 + pout + 0.004))
			else:
				var pxc := float(px) * cell
				var pz0 := float(pz) * cell
				var pz1 := float(pz + 1) * cell
				wb.box(Vector3(pxc - WALL_T * 0.5, ph, pz0),
					Vector3(pxc + WALL_T * 0.5, H, pz1))
				for ez in [pz0, pz1]:
					pob.box(Vector3(pxc - WALL_T * 0.5 - pout, 0, ez - pw),
						Vector3(pxc + WALL_T * 0.5 + pout, ph, ez + pw))
					if _brb != null:
						_brb.box(Vector3(pxc - WALL_T * 0.5 - pout - 0.006, ph - 0.10,
								ez - pw - 0.006),
							Vector3(pxc + WALL_T * 0.5 + pout + 0.006, ph, ez + pw + 0.006))
						_brb.box(Vector3(pxc - WALL_T * 0.5 - pout - 0.006, 0.16,
								ez - pw - 0.006),
							Vector3(pxc + WALL_T * 0.5 + pout + 0.006, 0.24, ez + pw + 0.006))
				pob.box(Vector3(pxc - WALL_T * 0.5 - pout, ph, pz0),
					Vector3(pxc + WALL_T * 0.5 + pout, ph + 0.20, pz1))
				if _brb != null:
					_brb.box(Vector3(pxc - WALL_T * 0.5 - pout - 0.004, ph + 0.20, pz0),
						Vector3(pxc + WALL_T * 0.5 + pout + 0.004, ph + 0.25, pz1))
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
		elif kind == "rug":
			# 大堂地毯：一块贴地的薄板 + 黄铜压条。0.012 米厚，
			# 比地面高一点点，不参与碰撞，走过去不会绊。
			var rgx := float(int(st.get("x", 0))) * cell
			var rgz := float(int(st.get("z", 0))) * cell
			var rgw := float(int(st.get("axis", 1))) * cell
			var rgd := float(int(st.get("value", 1))) * cell
			if rgw > 0.5 and rgd > 0.5:
				var rgb := Geom.Builder.new()
				rgb.mat = _mats.get("rug", _mats["floor"])
				rgb.want_tangents = false
				rgb.box(Vector3(rgx, 0.0, rgz), Vector3(rgx + rgw, 0.012, rgz + rgd))
				_add_builder(holder, rgb)
				# 深酒红宽边：整块毯子只剩一片墨绿时，远看像铺了块防水布。
				var bnd := Geom.Builder.new()
				bnd.mat = _mats.get("rug_band", rgb.mat)
				bnd.want_tangents = false
				bnd.box(Vector3(rgx + 0.34, 0.012, rgz + 0.34),
					Vector3(rgx + rgw - 0.34, 0.015, rgz + rgd - 0.34))
				_add_builder(holder, bnd)
				# 场心再压一层墨绿，边框才有宽度
				var fld := Geom.Builder.new()
				fld.mat = rgb.mat
				fld.want_tangents = false
				fld.box(Vector3(rgx + 1.14, 0.015, rgz + 1.14),
					Vector3(rgx + rgw - 1.14, 0.018, rgz + rgd - 1.14))
				_add_builder(holder, fld)
				if _brb != null:
					var t := 0.07
					_brb.box(Vector3(rgx, 0.012, rgz), Vector3(rgx + rgw, 0.020, rgz + t))
					_brb.box(Vector3(rgx, 0.012, rgz + rgd - t),
							Vector3(rgx + rgw, 0.020, rgz + rgd))
					_brb.box(Vector3(rgx, 0.012, rgz + t), Vector3(rgx + t, 0.020, rgz + rgd - t))
					_brb.box(Vector3(rgx + rgw - t, 0.012, rgz + t),
							Vector3(rgx + rgw, 0.020, rgz + rgd - t))
		elif kind == "counter":
			# 旅馆前台：贴墙一排木柜台，台面压一圈黄铜。x/axis 是横向格数与宽度，
			# value=1 表示柜台贴在这一行的南沿（大堂在南侧）。
			var kx0 := float(int(st.get("x", 0))) * cell
			var kx1 := kx0 + float(int(st.get("axis", 1))) * cell
			var kz := float(int(st.get("z", 0))) * cell
			var south := int(st.get("value", 0)) == 1
			var wz := kz + cell if south else kz
			var kdir := -1.0 if south else 1.0
			var kzb := wz + kdir * 0.05
			var kzf := wz + kdir * 0.90
			var kzmin := minf(kzb, kzf)
			var kzmax := maxf(kzb, kzf)
			var kbb := Geom.Builder.new()
			kbb.mat = _mats.get("wainscot", _mats["trim"])
			kbb.want_tangents = false
			kbb.box(Vector3(kx0 + 0.06, 0.0, kzmin), Vector3(kx1 - 0.06, 1.02, kzmax))
			_add_builder(holder, kbb)
			if _brb != null:
				_brb.box(Vector3(kx0, 1.02, kzmin - 0.05),
						Vector3(kx1, 1.09, kzmax + 0.05))
			blockers.append({
				"center": Vector3((kx0 + kx1) * 0.5, 0.55, (kzmin + kzmax) * 0.5),
				"size": Vector3(kx1 - kx0, 1.10, kzmax - kzmin),
			})
		elif kind == "ceil_hole":
			var hx := (float(int(st.get("x", 0))) + 0.5) * cell
			var hz := (float(int(st.get("z", 0))) + 0.5) * cell
			var hb := Geom.Builder.new()
			hb.mat = _mats["hole"]
			hb.want_tangents = false
			hb.box(Vector3(hx - 0.72, H - 0.030, hz - 0.55), Vector3(hx + 0.72, H - 0.008, hz + 0.55))
			_add_builder(holder, hb)
		elif kind == "ceil_missing":
			# 吊顶板缺失：一块 0.6 米见方的黑腔，边上挂两片塌下来的碎板。
			# 高度取这一格的吊顶高度，下沉吊顶里的缺板也跟着压下来。
			var mgx := int(st.get("x", 0))
			var mgz := int(st.get("z", 0))
			var mx := (float(mgx) + 0.5) * cell
			var mz := (float(mgz) + 0.5) * cell
			var mcy := float(data.ceil_y_at(mgx, mgz))
			var mb := Geom.Builder.new()
			mb.mat = _mats["hole"]
			mb.want_tangents = false
			mb.box(Vector3(mx - 0.33, mcy - 0.012, mz - 0.33),
				Vector3(mx + 0.33, mcy + 0.050, mz + 0.33))
			_add_builder(holder, mb)
			for k in range(2):
				var frag := MeshInstance3D.new()
				var fbm := BoxMesh.new()
				fbm.size = Vector3(0.30 + 0.10 * float(k), 0.016, 0.24)
				frag.mesh = fbm
				frag.material_override = _mats["ceil"]
				frag.position = Vector3(mx + 0.10 - 0.20 * float(k),
					mcy - 0.075, mz + 0.06 * float(k))
				frag.rotation = Vector3(0.22 - 0.12 * float(k), 0.6 * float(k), 0.16)
				frag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				holder.add_child(frag)
		elif kind == "rack":
			_build_rack(steel, card, st, cell, blockers)
		elif kind == "partition":
			_build_partition(part, st, cell, blockers)
		elif kind == "pipe":
			_build_pipe(pipe, st, cell, H)
	_add_builder(holder, steel)
	_add_builder(holder, card)
	_add_builder(holder, part)
	_add_builder(holder, pob)
	_add_builder(holder, pipe)
	if not blockers.is_empty():
		var body := StaticBody3D.new()
		body.collision_layer = Geom.LAYER_WORLD
		body.collision_mask = 0
		holder.add_child(body)
		for b in blockers:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = b["size"]
			cs.shape = sh
			cs.position = b["center"]
			cs.rotation = b.get("rot", Vector3.ZERO)
			body.add_child(cs)

## 下沉吊顶。生成器只记一个矩形（x/z/宽/高），这里补出板面和四周封边。
## 板顶到原吊顶之间的黑腔必须封住，否则从房间侧面能直接看到吊顶上方的空腔。
func _build_soffits(holder: Node3D, data, cell: float, H: float) -> void:
	var sb := Geom.Builder.new()
	sb.mat = _mats["ceil"]
	sb.want_tangents = false
	var drop := float(Data.SOFFIT_DROP)
	for st in data.structures:
		if str(st.get("type", "")) != "soffit":
			continue
		var x0 := float(int(st.get("x", 0))) * cell
		var z0 := float(int(st.get("z", 0))) * cell
		var x1 := x0 + float(int(st.get("axis", 0))) * cell
		var z1 := z0 + float(int(st.get("value", 0))) * cell
		if x1 - x0 < 0.1 or z1 - z0 < 0.1:
			continue
		var cy := H - drop
		# 下沉板本体（5 厘米厚，底面朝下）
		sb.box(Vector3(x0, cy, z0), Vector3(x1, cy + 0.05, z1))
		# 四周封边
		var t := 0.06
		sb.box(Vector3(x0, cy + 0.05, z0), Vector3(x0 + t, H, z1))
		sb.box(Vector3(x1 - t, cy + 0.05, z0), Vector3(x1, H, z1))
		sb.box(Vector3(x0 + t, cy + 0.05, z0), Vector3(x1 - t, H, z0 + t))
		sb.box(Vector3(x0 + t, cy + 0.05, z1 - t), Vector3(x1 - t, H, z1))
	if sb.is_empty():
		return
	var mi := _add_builder(holder, sb)
	if mi != null:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

## 仓储货架。每格一组：4 根立柱 + 3 层板 + 顶梁；value=1 时板上再放
## 2~4 个纸箱。碰撞只用一个整组盒子，玩家不会卡进层板缝里。
func _build_rack(steel: Geom.Builder, card: Geom.Builder,
		st: Dictionary, cell: float, blockers: Array) -> void:
	var gx := int(st.get("x", 0))
	var gz := int(st.get("z", 0))
	var axis := int(st.get("axis", 0))
	var cx := (float(gx) + 0.5) * cell
	var cz := (float(gz) + 0.5) * cell
	var half_l := 0.95
	var half_d := 0.30
	var x0 := cx - half_l
	var x1 := cx + half_l
	var z0 := cz - half_d
	var z1 := cz + half_d
	if axis == 1:
		x0 = cx - half_d
		x1 = cx + half_d
		z0 = cz - half_l
		z1 = cz + half_l
	for ux in [x0, x1]:
		for uz in [z0, z1]:
			# 立柱的顶面贴着层板、底面踩在地上，省掉上下两面。
			steel.box(Vector3(ux - 0.035, 0.0, uz - 0.035),
				Vector3(ux + 0.035, 2.0, uz + 0.035), SIDE_FACES)
	for yy in [0.16, 0.86, 1.56]:
		steel.box(Vector3(x0 - 0.02, yy, z0 - 0.02),
			Vector3(x1 + 0.02, yy + 0.04, z1 + 0.02))
	steel.box(Vector3(x0 - 0.02, 1.96, z0 - 0.02),
		Vector3(x1 + 0.02, 2.0, z1 + 0.02), SIDE_FACES)
	blockers.append({
		"center": Vector3(cx, 1.0, cz),
		"size": Vector3(x1 - x0 + 0.08, 2.0, z1 - z0 + 0.08),
	})
	if int(st.get("value", 0)) == 1:
		var h := Grid.hash_u32(seed, gx, gz, 0x51A3C0DE)
		var n := 2 + int(h % 3)
		for k in range(n):
			var t := -0.62 + 0.62 * float(k % 3)
			var yy2 := 0.90 if (k & 1) == 0 else 1.60
			var bx := cx
			var bz := cz
			if axis == 0:
				bx = cx + t
			else:
				bz = cz + t
			card.box(Vector3(bx - 0.22, yy2, bz - 0.19),
				Vector3(bx + 0.22, yy2 + 0.28, bz + 0.19))

## 生活区隔板。板长 3 米、在单元格里偏向一侧，留出约 2 米通行口；
## 整格封死会让数据层连通的区域在物理上走不过去。
func _build_partition(part: Geom.Builder, st: Dictionary, cell: float, blockers: Array) -> void:
	var gx := int(st.get("x", 0))
	var gz := int(st.get("z", 0))
	var axis := int(st.get("axis", 0))
	var h := 1.85 + 0.25 * float(int(st.get("value", 0)))
	var cx := (float(gx) + 0.5) * cell
	var cz := (float(gz) + 0.5) * cell
	var off := -0.55
	var half_l := 1.50
	var half_t := 0.035
	var x0 := cx - half_l + off
	var x1 := cx + half_l + off
	var z0 := cz - half_t
	var z1 := cz + half_t
	if axis == 1:
		x0 = cx - half_t
		x1 = cx + half_t
		z0 = cz - half_l + off
		z1 = cz + half_l + off
	part.box(Vector3(x0, 0.0, z0), Vector3(x1, h, z1))
	part.box(Vector3(x0 - 0.02, h, z0 - 0.02), Vector3(x1 + 0.02, h + 0.08, z1 + 0.02))
	if axis == 0:
		part.box(Vector3(x0 - 0.04, 0.0, z0 - 0.04), Vector3(x0 + 0.04, h + 0.10, z1 + 0.04))
		part.box(Vector3(x1 - 0.04, 0.0, z0 - 0.04), Vector3(x1 + 0.04, h + 0.10, z1 + 0.04))
	else:
		part.box(Vector3(x0 - 0.04, 0.0, z0 - 0.04), Vector3(x1 + 0.04, h + 0.10, z0 + 0.04))
		part.box(Vector3(x0 - 0.04, 0.0, z1 - 0.04), Vector3(x1 + 0.04, h + 0.10, z1 + 0.04))
	blockers.append({
		"center": Vector3((x0 + x1) * 0.5, h * 0.5, (z0 + z1) * 0.5),
		"size": Vector3(x1 - x0, h, z1 - z0),
	})

## 天花管线。轴 0 沿 x、轴 1 沿 z；每格一段，段端微微重叠，
## 相邻块在接缝处不会露出一条黑缝。
func _build_pipe(pipe: Geom.Builder, st: Dictionary, cell: float, H: float) -> void:
	var gx := int(st.get("x", 0))
	var gz := int(st.get("z", 0))
	var axis := int(st.get("axis", 0))
	var v := int(st.get("value", 0))
	var x0 := float(gx) * cell - 0.02
	var x1 := float(gx + 1) * cell + 0.02
	var z0 := float(gz) * cell - 0.02
	var z1 := float(gz + 1) * cell + 0.02
	var cx := (float(gx) + 0.5) * cell
	var cz := (float(gz) + 0.5) * cell
	if axis == 0:
		if v == 0:
			_add_pipe_run(pipe, Vector3(x0, H - 0.30, cz - 0.10),
				Vector3(x1, H - 0.30, cz - 0.10), 0.055)
			_add_pipe_run(pipe, Vector3(x0, H - 0.40, cz + 0.12),
				Vector3(x1, H - 0.40, cz + 0.12), 0.045)
		elif v == 1:
			pipe.box(Vector3(x0, H - 0.52, cz - 0.23),
				Vector3(x1, H - 0.22, cz + 0.23))
			pipe.box(Vector3(x0, H - 0.56, cz - 0.26),
				Vector3(x1, H - 0.52, cz + 0.26))
		else:
			pipe.box(Vector3(x0, H - 0.35, cz - 0.17),
				Vector3(x1, H - 0.31, cz + 0.17))
			pipe.box(Vector3(x0, H - 0.40, cz - 0.19),
				Vector3(x1, H - 0.31, cz - 0.17))
			pipe.box(Vector3(x0, H - 0.40, cz + 0.17),
				Vector3(x1, H - 0.31, cz + 0.19))
	else:
		if v == 0:
			_add_pipe_run(pipe, Vector3(cx - 0.10, H - 0.30, z0),
				Vector3(cx - 0.10, H - 0.30, z1), 0.055)
			_add_pipe_run(pipe, Vector3(cx + 0.12, H - 0.40, z0),
				Vector3(cx + 0.12, H - 0.40, z1), 0.045)
		elif v == 1:
			pipe.box(Vector3(cx - 0.23, H - 0.52, z0),
				Vector3(cx + 0.23, H - 0.22, z1))
			pipe.box(Vector3(cx - 0.26, H - 0.56, z0),
				Vector3(cx + 0.26, H - 0.52, z1))
		else:
			pipe.box(Vector3(cx - 0.17, H - 0.35, z0),
				Vector3(cx + 0.17, H - 0.31, z1))
			pipe.box(Vector3(cx - 0.19, H - 0.40, z0),
				Vector3(cx - 0.17, H - 0.31, z1))
			pipe.box(Vector3(cx + 0.17, H - 0.40, z0),
				Vector3(cx + 0.19, H - 0.31, z1))

## 八棱柱管道。5 米一段、8 个侧面，近看有圆形高光，远看只多出几十个
## 三角形；比方盒更像原页里那种暴露的金属管。
func _add_pipe_run(b: Geom.Builder, a: Vector3, c: Vector3, radius: float) -> void:
	var axis := (c - a)
	if axis.length_squared() < 0.000001:
		return
	axis = axis.normalized()
	var up := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var u := axis.cross(up).normalized()
	var v := axis.cross(u).normalized()
	var sides := 8
	for k in range(sides):
		var a0 := TAU * float(k) / float(sides)
		var a1 := TAU * float(k + 1) / float(sides)
		var n0 := u * cos(a0) + v * sin(a0)
		var n1 := u * cos(a1) + v * sin(a1)
		b.quad(a + n0 * radius, a + n1 * radius, c + n1 * radius, c + n0 * radius,
			(n0 + n1).normalized())
	# 段端不封口：管线沿世界坐标连续，相邻格/相邻块都重叠 40mm，
	# 端面永远埋在下一段里，画出来也看不见。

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
	var lid := str(def.get("id", ""))
	var fixtures := lid == "L0" or lid == "L1" or lid == "L7" or lid == "L9" \
		or lid == "L10" or lid == "L11"
	var used_fixtures := _fixture_state() if fixtures else {}
	for i in range(data.props.size()):
		var pd: Dictionary = data.props[i]
		var id := str(pd.get("id", ""))
		# 旅馆不摆垃圾桶和纸箱：Wikidot 的 L5 是"异常整洁、自己会变干净"，
		# 锈铁垃圾桶和搬家纸箱是 L0/L1 的破败感。
		if _wainscot and (id == "prop_trash_can_metal" or id == "prop_box_cardboard"):
			continue
		var node: Node3D = null
		if fixtures:
			node = _make_fixture(id, bool(pd.get("collide", false)))
			# 容器搜刮过就保持空壳；拿走整件（灭火器）的直接不再生成。
			# 否则走出卸载半径再回来，柜子会凭空补满。
			# 有隔板的柜子不管 once 都要挂 uid：柜内物品也要跟着存档走，
			# 不然放进去的东西走远就没了。
			if node != null:
				var shelves_v: Array = node.get("shelves") if node.get("shelves") != null else []
				var drawers_v := bool(node.get("drawers_enabled"))
				var phys_v := drawers_v or bool(node.get("lid_enabled")) \
					or bool(node.get("surface_loot"))
				var keep_uid := bool(node.get("once")) or not shelves_v.is_empty() or phys_v
				var fuid := _chunk_uid(int(data.cx), int(data.cz), i)
				var restored_v := false
				if keep_uid:
					node.set_meta("fixture_uid", fuid)
				if used_fixtures.has(fuid):
					var st = used_fixtures[fuid]
					if bool(node.get("remove_on_take")):
						node.free()
						continue
					# 老存档里存的是 true，新格式是 {used, items}
					if st is Dictionary:
						var was_used := bool(st.get("used", false))
						node.set("used", was_used)
						if was_used:
							node.set("enabled", false)
						var items: Array = st.get("items", [])
						if not items.is_empty() and node.has_method("restore_shelf_items"):
							node.call("restore_shelf_items", items)
							restored_v = true
					else:
						node.set("used", true)
						node.set("enabled", false)
				if bool(node.get("once")):
					node.connect("searched", Callable(self, "_on_fixture_searched"))
				if not shelves_v.is_empty() or phys_v:
					node.connect("stored_changed", Callable(self, "_on_fixture_stored"))
				# 开放货架没有"打开"这一步，东西得在第一次进视野时摆上。
				# 存档里有货（哪怕全被拿空、只剩一排 null）就不补；
				# 空数组说明这条 uid 只是老存档的"搜过了"标记，按新规则重新摆。
				if bool(node.get("open_shelf")) and not restored_v:
					node.call("fill_open_shelf")
		if node == null:
			if not ModelsDB.has(id):
				continue
			var info := ModelsDB.spawn_grounded(id, bool(pd.get("collide", false)))
			node = info.get("node")
		if node == null:
			continue
		var pc: Vector2i = pd["cell"]
		if pd.has("pos"):
			# 室外道具由生成器写到精确的局部坐标；室内仍用格中心。
			var pp: Vector3 = pd["pos"]
			node.position = Vector3(pp.x, float(pd.get("y", pp.y)), pp.z)
		else:
			node.position = Grid.local_cell_center(pc, def)
			# 靠墙道具由生成器给格内偏移：柜子、桌子的背面贴墙，正面朝房间。
			var off: Vector3 = pd.get("off", Vector3.ZERO)
			node.position += off
			# 室内道具默认贴地；室外的高度场道具由生成器写 y。
			node.position.y = float(pd.get("y", 0.0))
		node.rotation.y = float(int(pd.get("yaw", 0))) * TAU / 16.0
		# 旅馆的木器统一换成墙裙材质：书柜的浅灰做旧松木、边柜的现代浅橡木
		# 摆进 1930 年代大堂都像从宜家搬来的。
		if _wainscot and (id == "prop_bookshelf" or id == "prop_cabinet_wood"):
			_hotel_wood(node)
		# 旅馆的空书柜现场摆书：模型是空书格，摆进去才像书柜。
		if _wainscot and id == "prop_bookshelf":
			_dress_bookshelf(node, data)
		holder.add_child(node)
	# 细节层：地面杂物（+ 后续污渍）。放在道具之后，因为它要避开已被占用的格。
	# uid 由这里给：捡走的散落物要和补给一样记进存档，回头不再长出来。
	var cx := int(data.cx)
	var cz := int(data.cz)
	# 旅馆层不撒地面杂物：纸片、瓶盖、碎屑是 L0/L1 的破败感，
	# L5 的大堂和走廊是"擦得发亮"的，地上只该有摆好的东西。
	if not _wainscot:
		Detail.build(holder, data, cell,
			func(i: int) -> int: return _clutter_uid(cx, cz, i), _loot_state())

## 把一件木器整体换成墙裙的胡桃木材质。
func _hotel_wood(node: Node3D) -> void:
	var wood: Material = _mats.get("wainscot")
	if wood == null:
		return
	for c in node.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			mi.material_override = wood

## 空书柜摆一排书脊。模型本身是空架，暗场里读成一排白格子，像仓库货架。
## 用几何直接摆书比下载带书的模型快，也不用改导入流程。
func _dress_bookshelf(node: Node3D, data) -> void:
	# 给开发工具一个抓手：截图脚本靠这个组把镜头摆到书柜正面。
	# 只认出生块里的那一个，别的分块也会生成书柜，进组会把镜头带跑。
	if int(data.cx) == 0 and int(data.cz) == 0:
		node.add_to_group("hotel_bookshelf")
	# 书脊颜色要够亮。深红、墨绿、藏蓝这类"皮面书"在 3 米外只剩一条黑边，
	# 得往亮处抬一档，远看才是成排的书。
	var cols := [
		Color(0.46, 0.16, 0.12), Color(0.16, 0.30, 0.18),
		Color(0.16, 0.22, 0.40), Color(0.56, 0.42, 0.22),
		Color(0.34, 0.24, 0.15),
	]
	var bs: Array = []
	for i in range(cols.size()):
		var b := Geom.Builder.new()
		# 名字里必须带 leather：plain_material 按名字猜材质族，
		# "book" 不在表里会兜底成金属板，一排书脊全变成灰绿色的铁片。
		b.mat = Geom.plain_material("hotel_book_leather_%d" % i, cols[i], 0.84)
		b.want_tangents = false
		bs.append(b)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5B00C5
	var shelf_w := 1.08
	# 书架五层，层板间距约 0.36 米
	for sy: float in [0.20, 0.56, 0.92, 1.28, 1.64]:
		var x := -shelf_w * 0.5
		while x < shelf_w * 0.5 - 0.04:
			var bw := rng.randf_range(0.026, 0.052)
			var bh := rng.randf_range(0.19, 0.26)
			# 书脊贯穿整个柜深：书柜模型的正面朝向不确定，
			# 只摆在某一侧会被层板或背板挡住。
			var bd := rng.randf_range(0.30, 0.38)
			var bi: int = rng.randi() % bs.size()
			(bs[bi] as Geom.Builder).box(Vector3(x, sy, -bd * 0.5),
				Vector3(x + bw, sy + bh, bd * 0.5))
			x += bw + rng.randf_range(0.0, 0.004)
	for i in range(bs.size()):
		var b2: Geom.Builder = bs[i]
		var mi := b2.build(b2.mat)
		if mi != null:
			node.add_child(mi)

## L0/L1 的静态陈设不再只是装饰：办公桌、饮水机、纸箱、货架、配电箱
## 都接上 ilabel()/interact()。映射只对这两层生效，其他分块层的 props
## 保持原样。返回 null 表示这个 id 不归这里管，走原来的纯模型路径。
func _make_fixture(id: String, data_collide: bool) -> Node3D:
	var f = PropsScript.Fixture.new()
	f.collide = data_collide
	match id:
		"prop_water_cooler":
			f.model = id
			f.box = Vector3(0.40, 1.11, 0.40)
			f.label_key = "interact_fountain"
			f.loot = ["almond", "water_bottle"]
			f.once = true
			f.sound = "world/drop"
		"prop_shelf_metal":
			f.model = id
			f.box = Vector3(0.96, 2.00, 0.32)
			f.label_key = "interact_shelf"
			f.loot = ["cloth", "plastic", "paper_pen"]
			f.sound = "world/creak_2"
			# 敞开式货架：东西直接摆在模型自己的层板上，右键就拿。
			# 层板高度按模型实测（Shelf_01，缩到 2.0 米后的板面）。
			f.open_shelf = true
			f.shelves = [0.385, 0.625, 0.913, 1.154, 1.442, 1.731, 1.99]
			f.shelf_slots = 3
			f.shelf_x_step = 0.26
			f.shelf_z = 0.0
		"prop_crate_wood":
			f.model = id
			f.box = Vector3(0.80, 0.70, 0.80)
			f.label_key = "interact_crate"
			f.loot = ["wood", "nails", "wood", "nails", "cloth"]
			f.once = true
			f.sound = "world/creak_3"
			# 木箱有独立盖子：掀开，东西在箱子里。
			f.lid_enabled = true
		"prop_box_cardboard":
			f.model = id
			f.box = Vector3(0.50, 0.50, 0.50)
			f.label_key = "interact_box"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.sound = "world/page"
		"prop_trash_can_metal":
			f.model = id
			f.box = Vector3(0.40, 0.70, 0.40)
			f.label_key = "interact_trash"
			f.loot = ["cloth", "plastic"]
			f.once = true
			f.sound = "world/drop"
		"wet_floor_sign":
			f.model = id
			f.box = Vector3(0.60, 0.92, 0.60)
			f.label_key = "interact_wet_floor"
		"prop_chair_school":
			f.model = id
			f.box = Vector3(0.50, 1.00, 0.50)
			f.label_key = "interact_chair"
			f.sound = "world/creak_2"
		"plant":
			f.model = id
			f.box = Vector3(0.55, 1.10, 0.55)
			f.label_key = "interact_plant"
		"l0_desk":
			f.model = "prop_desk_metal"
			f.box = Vector3(1.50, 0.78, 0.85)
			f.label_key = "interact_desk"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.collide = true
			f.sound = "world/creak_2"
			# 办公桌两列共六个抽屉，各拉各的。
			f.drawers_enabled = true
		"l0_office_chair":
			f.model = "prop_office_chair"
			f.box = Vector3(0.62, 1.00, 0.62)
			f.label_key = "interact_chair"
		"l0_cabinet":
			f.model = "prop_cabinet"
			f.box = Vector3(0.80, 1.82, 0.62)
			f.label_key = "interact_cabinet"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.collide = true
			f.sound = "world/creak_3"
			# 四个抽屉各拉各的，东西躺在抽屉里，自己伸手拿。
			f.drawers_enabled = true
		"l0_ext":
			f.model = "prop_extinguisher_kr"
			f.box = Vector3(0.30, 0.62, 0.30)
			f.label_key = "interact_ext"
			f.loot = ["fire_ext"]
			f.once = true
			f.remove_on_take = true
			f.sound = "world/drop"
		"l0_mop":
			f.shape = "bucket"
			f.color = Color(0.48, 0.50, 0.52)
			f.box = Vector3(0.48, 0.90, 0.48)
			f.label_key = "interact_mop"
			f.loot = ["cloth"]
			f.once = true
			f.sound = "world/drop"
		"l1_shelf":
			f.model = "prop_shelf_steel"
			f.box = Vector3(1.92, 2.00, 0.64)
			f.label_key = "interact_shelf"
			f.msg_key = "l1_search_shelf"
			f.loot = ["cloth", "plastic", "paper_pen", "wood"]
			f.sound = "world/creak_2"
			# 五层钢架同样敞开：层板高度按 steel_frame_shelves_01 实测。
			f.open_shelf = true
			f.shelves = [0.13, 0.60, 1.07, 1.54, 1.99]
			f.shelf_slots = 3
			f.shelf_x_step = 0.28
			f.shelf_z = 0.0
		"l1_locker":
			f.model = "prop_cabinet"
			f.box = Vector3(0.82, 1.82, 0.64)
			f.label_key = "interact_locker"
			f.msg_key = "l1_search_locker"
			f.loot = ["cloth", "paper_pen", "plastic"]
			f.once = true
			f.sound = "world/creak_3"
			f.drawers_enabled = true
		"pp_locker_metal":
			# 单门金属储物柜。一人多高、内部是空的，可以钻进去躲实体；
			# 门是独立节点，模型自带半开的门缝，躲在里面能看见外面一条缝。
			f.model = id
			f.box = Vector3(0.55, 1.80, 0.50)
			f.label_key = "interact_locker"
			f.loot = ["cloth", "paper_pen", "plastic"]
			f.once = true
			f.can_hide = true
			# 不能给整只柜子一个实心碰撞盒：里面的东西会被挤出来。
			# 柜壁、顶底、隔板各建薄碰撞（见 Fixture._build_shell），
			# 正面留空，东西才落得住，人也才钻得进去。
			f.collide = false
			f.sound = "world/creak_3"
			# 两层隔板，每层 3 个位置：柜子里能真摆 6 件东西。
			# 高度按柜内净空 1.79m 分：0.60 和 1.20 各一块，
			# 下层放瓶子罐子，上层放纸箱杂物，中间留 0.6m 够拿。
			f.shelves = [0.60, 1.20]
			f.shelf_slots = 3
		"l1_bed":
			f.model = "prop_bed"
			f.box = Vector3(1.00, 0.62, 2.00)
			f.label_key = "interact_sleep"
			f.sound = "world/creak_2"
			# 床不是翻找容器：躺下睡觉，理智够高才睡得着。
			f.sleep_bed = true
		"l1_table":
			f.model = "prop_table_wood"
			f.box = Vector3(1.30, 0.76, 0.85)
			f.label_key = "interact_table"
			f.msg_key = "l1_search_table"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.sound = "world/page"
			# 桌上的东西直接摆在台面上，看得见就拿，不用翻找。
			f.surface_loot = true
		"l1_notice":
			f.model = "prop_whiteboard"
			f.box = Vector3(1.20, 1.20, 0.16)
			f.label_key = "interact_notice"
			f.msg_key = "l1_read_notice"
			f.sound = "world/page"
		"prop_barrel":
			f.model = id
			f.box = Vector3(0.58, 0.88, 0.58)
			f.label_key = "interact_barrel"
			f.msg_key = "l1_search_barrel"
			f.loot = ["water_bottle", "almond", "cloth"]
			f.once = true
			f.sound = "world/drop"
		"power_box":
			f.model = id
			f.box = Vector3(0.52, 1.00, 0.34)
			f.label_key = "interact_breaker"
			f.msg_key = "l1_search_breaker"
			f.loot = ["electronics", "plastic"]
			f.once = true
			f.sound = "world/creak_1"
		"prop_toolbox_metal":
			f.model = id
			f.box = Vector3(0.55, 0.30, 0.32)
			f.label_key = "interact_toolbox"
			f.msg_key = "l1_search_toolbox"
			f.loot = ["nails", "wood", "plastic"]
			f.once = true
			f.sound = "world/drop"
			# 工具箱有独立盖子：掀开自己拿，不弹搜刮提示。
			f.lid_enabled = true
		"l7_debris":
			f.shape = "debris"
			f.box = Vector3(1.05, 0.42, 0.85)
			f.color = Color(0.34, 0.24, 0.16)
			f.label_key = "interact_debris"
			f.loot = ["cloth", "plastic"]
			f.once = true
			f.sound = "world/drop"
		"l7_buoy":
			f.shape = "buoy"
			f.box = Vector3(0.62, 0.88, 0.62)
			f.color = Color(0.72, 0.30, 0.08)
			f.label_key = "interact_buoy"
			f.sound = "world/creak_1"
		"l7_cable":
			f.shape = "cable"
			f.box = Vector3(0.82, 0.34, 0.82)
			f.color = Color(0.16, 0.15, 0.14)
			f.label_key = "interact_cable"
			f.sound = "world/creak_2"
		"l7_hatch":
			f.shape = "hatch"
			f.box = Vector3(0.96, 0.26, 0.96)
			f.color = Color(0.30, 0.29, 0.26)
			f.label_key = "interact_hatch"
			f.loot = ["almond", "water_bottle"]
			f.once = true
			f.sound = "world/creak_3"
		"l7_bones":
			f.shape = "bones"
			f.box = Vector3(0.90, 0.40, 0.70)
			f.color = Color(0.74, 0.71, 0.62)
			f.label_key = "interact_bones"
			f.sound = "world/creak_1"
		"l7_vent":
			f.shape = "vent"
			f.box = Vector3(0.70, 0.30, 0.70)
			f.color = Color(0.12, 0.11, 0.10)
			f.label_key = "interact_vent"
			f.sound = "world/drop"
		"l7_bookcase":
			f.model = "prop_shelf_metal"
			f.box = Vector3(0.96, 2.00, 0.32)
			f.label_key = "interact_bookcase"
			f.loot = ["paper_pen", "cloth"]
			f.collide = true
			f.sound = "world/creak_2"
			f.open_shelf = true
			f.shelves = [0.385, 0.625, 0.913, 1.154, 1.442, 1.731, 1.99]
			f.shelf_slots = 3
			f.shelf_x_step = 0.26
			f.shelf_z = 0.0
		"l7_table":
			f.model = "prop_table_wood"
			f.box = Vector3(1.30, 0.76, 0.85)
			f.label_key = "interact_table"
			f.loot = ["almond", "cloth"]
			f.once = true
			f.sound = "world/page"
			f.surface_loot = true
		"l7_chair":
			f.model = "prop_office_chair"
			f.box = Vector3(0.62, 1.00, 0.62)
			f.label_key = "interact_chair"
			f.sound = "world/creak_2"
		"l9_mailbox":
			f.shape = "mailbox"
			f.box = Vector3(0.38, 1.12, 0.40)
			f.color = Color(0.20, 0.24, 0.20)
			f.label_key = "interact_mailbox"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.sound = "world/page"
		"l9_trash":
			f.shape = "bin"
			f.box = Vector3(0.56, 0.96, 0.56)
			f.color = Color(0.24, 0.25, 0.25)
			f.label_key = "interact_trash"
			f.loot = ["cloth", "plastic"]
			f.once = true
			f.sound = "world/drop"
		"l9_gate":
			f.shape = "gate"
			f.box = Vector3(1.80, 1.06, 0.14)
			f.color = Color(0.28, 0.22, 0.15)
			f.label_key = "interact_gate"
			f.sound = "world/creak_2"
		"l9_tap":
			f.shape = "tap"
			f.box = Vector3(0.24, 0.96, 0.24)
			f.color = Color(0.42, 0.45, 0.47)
			f.label_key = "interact_tap"
			f.loot = ["water_bottle"]
			f.sound = "world/drop"
		"l9_breaker":
			f.shape = "breaker"
			f.box = Vector3(0.54, 1.02, 0.30)
			f.color = Color(0.30, 0.34, 0.32)
			f.label_key = "interact_breaker"
			f.loot = ["electronics", "plastic"]
			f.once = true
			f.sound = "world/creak_1"
		"l9_car":
			f.shape = "car"
			f.box = Vector3(2.00, 1.55, 4.50)
			f.color = Color(0.20, 0.21, 0.23)
			f.label_key = "interact_car"
			f.loot = ["cloth", "plastic", "electronics"]
			f.once = true
			f.collide = true
			f.solid = true
			f.sound = "world/creak_2"
		# ---- L10 麦田 ----
		"l10_sheaf":
			f.shape = "sheaf"
			f.box = Vector3(0.52, 0.98, 0.52)
			f.color = Color(0.72, 0.62, 0.30)
			f.label_key = "interact_sheaf"
			f.loot = ["cloth"]
			f.once = true
			f.sound = "world/page"
			f.msg_key = "l10_msg_sheaf"
		"l10_soil":
			f.shape = "soilmound"
			f.box = Vector3(1.24, 0.38, 1.12)
			f.color = Color(0.28, 0.21, 0.13)
			f.label_key = "interact_soil"
			f.sound = "world/drop"
			f.msg_key = "l10_msg_worms"
		"l10_hay":
			f.shape = "haybale"
			f.box = Vector3(1.18, 0.90, 0.90)
			f.color = Color(0.66, 0.55, 0.28)
			f.label_key = "interact_hay"
			f.loot = ["cloth"]
			f.once = true
			f.sound = "world/creak_2"
		"l10_scarecrow":
			f.shape = "scarecrow"
			f.box = Vector3(1.70, 2.20, 0.60)
			f.color = Color(0.34, 0.27, 0.18)
			f.label_key = "interact_scarecrow"
			f.loot = ["cloth"]
			f.once = true
			f.sound = "world/creak_1"
			f.msg_key = "l10_msg_scarecrow"
		"l10_pump":
			f.shape = "pump"
			f.box = Vector3(0.68, 1.24, 0.62)
			f.color = Color(0.38, 0.40, 0.38)
			f.label_key = "interact_pump"
			f.loot = ["water_bottle"]
			f.sound = "world/drop"
		"l10_trough":
			f.shape = "trough"
			f.box = Vector3(1.68, 0.60, 0.78)
			f.color = Color(0.34, 0.30, 0.22)
			f.label_key = "interact_trough"
			f.loot = ["water_bottle"]
			f.sound = "world/drop"
		"l10_gate":
			f.shape = "gate"
			f.box = Vector3(1.80, 1.06, 0.14)
			f.color = Color(0.40, 0.31, 0.20)
			f.label_key = "interact_gate"
			f.sound = "world/creak_2"
		"l10_woodpile":
			f.shape = "woodpile"
			f.box = Vector3(1.00, 0.62, 0.92)
			f.color = Color(0.33, 0.24, 0.15)
			f.label_key = "interact_woodpile"
			f.loot = ["wood", "nails", "wood"]
			f.once = true
			f.sound = "world/creak_3"
		"l10_nailcrate":
			f.model = "prop_crate_wood"
			f.box = Vector3(0.78, 0.70, 0.78)
			f.color = Color(0.38, 0.29, 0.18)
			f.label_key = "interact_nailcrate"
			f.loot = ["nails", "wood", "nails"]
			f.once = true
			f.sound = "world/creak_3"
		"l11_bin":
			f.shape = "bin"
			f.box = Vector3(0.56, 0.96, 0.56)
			f.color = Color(0.22, 0.24, 0.23)
			f.label_key = "interact_trash"
			f.loot = ["cloth", "plastic"]
			f.once = true
			f.sound = "world/drop"
		"l11_car":
			f.shape = "car"
			f.box = Vector3(2.00, 1.55, 4.50)
			f.color = Color(0.30, 0.31, 0.33)
			f.label_key = "interact_car"
			f.loot = ["cloth", "plastic", "electronics"]
			f.once = true
			f.collide = true
			f.solid = true
			f.sound = "world/creak_2"
		"l11_pillar":
			f.shape = "ad_pillar"
			f.box = Vector3(0.62, 3.18, 0.62)
			f.color = Color(0.42, 0.34, 0.26)
			f.label_key = "interact_pillar"
			f.message_key = "l11_pillar_text"
			f.sound = "world/page"
		"l11_billboard":
			f.shape = "billboard"
			f.box = Vector3(3.36, 3.13, 0.42)
			f.color = Color(0.30, 0.32, 0.34)
			f.label_key = "interact_billboard"
			f.message_key = "l11_billboard_text"
			f.sound = "world/page"
		"l11_barrier":
			f.shape = "barrier"
			f.box = Vector3(2.30, 1.18, 0.60)
			f.color = Color(0.62, 0.44, 0.12)
			f.label_key = "interact_barrier"
			f.message_key = "l11_barrier_text"
			f.sound = "world/creak_1"
			f.collide = true
		"l11_shelf":
			f.shape = "shelf"
			f.box = Vector3(2.00, 2.00, 0.62)
			f.color = Color(0.34, 0.29, 0.23)
			f.label_key = "interact_shelf"
			f.loot = ["almond", "ration", "water_bottle"]
			f.once = true
			f.sound = "world/page"
		"l11_tap":
			f.shape = "tap"
			f.box = Vector3(0.24, 0.96, 0.24)
			f.color = Color(0.42, 0.45, 0.47)
			f.label_key = "interact_tap"
			f.loot = ["water_bottle"]
			f.sound = "world/drop"
		"l11_memorial":
			f.shape = "memorial"
			f.box = Vector3(2.80, 1.52, 0.44)
			f.color = Color(0.55, 0.55, 0.52)
			f.label_key = "interact_memorial"
			f.message_key = "l11_memorial_text"
			f.sound = "world/page"
		_:
			return null
	f.build()
	return f

## 一层一份的动态状态表。uid 里已经带了块坐标，重载同一块时查同一个键。
## 按层拆开是因为 L0 与 L1 都从 (0,0) 开始，共享一张表会互相误判。
func _level_state(table: Dictionary) -> Dictionary:
	var lid := str(def.get("id", ""))
	var inner = table.get(lid)
	if inner == null:
		inner = {}
		table[lid] = inner
	return inner

func _loot_state() -> Dictionary:
	# 不走全局名 Game：--script 工具加载本脚本时全局 autoload 名编译不过，
	# 与本文件其它地方取 autoload 的方式保持一致。
	var g := get_node_or_null("/root/Game")
	if g == null:
		return {}
	return _level_state(g.chunk_loot_taken)

func _fixture_state() -> Dictionary:
	var g := get_node_or_null("/root/Game")
	if g == null:
		return {}
	return _level_state(g.chunk_fixtures_used)

## 块坐标 + 数组下标的纯整数编码。生成器重跑时同一份补给拿到同一个 uid，
## 所以"已拾取"集合不需要额外记录位置或物品名。
func _chunk_uid(cx: int, cz: int, idx: int) -> int:
	return _pack_uid(CHUNK_UID_BASE, cx, cz, idx)

## 散落物用同一套坐标编码，只换标记位。
func _clutter_uid(cx: int, cz: int, idx: int) -> int:
	return _pack_uid(CLUTTER_UID_BASE, cx, cz, idx)

func _pack_uid(base: int, cx: int, cz: int, idx: int) -> int:
	var x := (cx + 32768) & 0xFFFF
	var z := (cz + 32768) & 0xFFFF
	return base | (x << 28) | (z << 12) | (idx & CHUNK_UID_IDX_MASK)

## 拾取回调。动态掉落的 uid 是小编号，不记进分块状态表。
func mark_loot_taken(uid: int) -> void:
	if uid < CHUNK_UID_BASE:
		return
	_loot_state()[uid] = true

func mark_fixture_used(uid: int) -> void:
	if uid < CHUNK_UID_BASE:
		return
	var tbl := _fixture_state()
	var prev = tbl.get(uid)
	# 已经存成字典的（柜子里有东西）只翻 used 位，不能整条覆盖成 true，
	# 否则搜一次柜子就把里面摆的东西从存档里抹掉了。
	if prev is Dictionary:
		prev["used"] = true
	else:
		tbl[uid] = true

func _on_fixture_searched(uid: int) -> void:
	mark_fixture_used(uid)

## 柜内物品变动：整份写回 {used, items}。used 位沿用上一次的值，
## 放东西不该让柜子变成"已搜过"，也不该把搜过的柜子变回没搜过。
func _on_fixture_stored(uid: int, items: Array) -> void:
	if uid < CHUNK_UID_BASE:
		return
	var tbl := _fixture_state()
	var prev = tbl.get(uid)
	var was_used := false
	if prev is Dictionary:
		was_used = bool(prev.get("used", false))
	elif prev != null:
		was_used = true
	tbl[uid] = {"used": was_used, "items": items.duplicate(true)}

func _add_loot(holder: Node3D, data, cell: float) -> void:
	var taken := _loot_state()
	for i in range(data.loot.size()):
		var lt: Dictionary = data.loot[i]
		var id := str(lt.get("id", ""))
		if id == "":
			continue
		var uid := _chunk_uid(int(data.cx), int(data.cz), i)
		if taken.has(uid):
			continue
		var lc: Vector2i = lt["cell"]
		var p := Grid.local_cell_center(lc, def)
		p += Vector3(float(lt.get("ox", 0)) / 1000.0, 0.0, float(lt.get("oz", 0)) / 1000.0)
		p.y = float(lt.get("y", 0.055))
		PickupsScript.spawn(holder, id, int(lt.get("count", 1)), p, {}, uid)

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
			# 原型在 _warmup() 里被藏起来并停用，duplicate() 会把这两项状态
			# 一起复制过来。不在这里还原，前哨站的电脑就永远隐身。
			pc.visible = true
			pc.process_mode = Node.PROCESS_MODE_INHERIT
			pc.position = Grid.local_cell_center(lc, def) + Vector3(0.9, 0, -0.9)
			pc.rotation.y = PI
			holder.add_child(pc)
		elif kind == "tear_nest":
			_spawn_nest_tear(holder, data, lm)
		elif kind.begins_with("exit_door:"):
			_spawn_exit_door(holder, data, kind, lc)
	# 地标补给/合成台已经写进 data.loot / data.crafting，不在这里重复。

## 墙体上的跨层门。生成器只挑「北墙或西墙仍在」的格子，所以这里按同一条
## 边把门扇贴到室内一侧；东/南墙由邻块渲染，贴上去会悬空。
func _spawn_exit_door(holder: Node3D, data, kind: String, lc: Vector2i) -> void:
	var parts := kind.split(":")
	var to := "L2"
	var style := "metal"
	if parts.size() > 1 and parts[1] != "":
		to = parts[1]
	if parts.size() > 2 and parts[2] != "":
		style = parts[2]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(Grid.hash_u32(seed, data.cx * 131 + lc.x,
		data.cz * 131 + lc.y, 0x5EEDD00D))
	var door: Area3D = PropsScript.exit_door(style, to, rng)
	var pos := Grid.local_cell_center(lc, def)
	var rot := 0.0
	if data.has_wall_h(lc.x, lc.y):
		pos.z = float(lc.y) * float(data.cell) + WALL_T * 0.5 + 0.10
	else:
		pos.x = float(lc.x) * float(data.cell) + WALL_T * 0.5 + 0.10
		rot = PI * 0.5
	# 门扇的碰撞体本身是 World 层；Area 只负责交互探测。
	door.position = pos
	door.rotation.y = rot
	holder.add_child(door)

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

## 旅馆挂画的画面材质：直接用现成的油画贴图。
## 那张贴图是"整幅带金框的成品图"，四周还有灰色背景，所以先裁出画面区域，
## 否则画框里会再套一圈金框和灰边。
## 加载不到（资源没导入/被裁剪）就退回深褐纯色，至少不会变成一块白板。
static func _hotel_canvas_material(path: String) -> StandardMaterial3D:
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("hotel canvas texture missing: " + path)
		return Geom.plain_material("hotel_canvas", Color(0.56, 0.45, 0.32), 0.88)
	# 贴图是"整幅带金框的成品图"，四周还有灰底。运行时裁出画面区域：
	# AtlasTexture 在 3D 材质里不生效（画面会整块变白），必须真裁一张新图。
	var out_tex: Texture2D = tex
	var img := tex.get_image()
	if img != null:
		var iw := img.get_width()
		var ih := img.get_height()
		var r := Rect2i(int(float(iw) * 0.036), int(float(ih) * 0.118),
			int(float(iw) * 0.928), int(float(ih) * 0.680))
		r = r.intersection(Rect2i(0, 0, iw, ih))
		if r.size.x > 8 and r.size.y > 8:
			var sub := img.get_region(r)
			# 没有 mipmap 的贴图在十几米外采样会退化成平均值，
			# 整幅画糊成一块深色板。
			sub.generate_mipmaps()
			out_tex = ImageTexture.create_from_image(sub)
	var m := StandardMaterial3D.new()
	m.albedo_texture = out_tex
	# 油画本身偏亮（粉白天光），4.4 能量的吊灯下会整幅过曝成白板。
	# albedo 乘一个中性灰把亮度压下来，画里的树和房子才浮得出来。
	m.albedo_color = Color(0.92, 0.90, 0.88)
	m.roughness = 0.86
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func _make_materials() -> void:
	# 默认值只给没有 level 钩子的极端兜底；正常走 level._*_material_info()。
	var wi := {"id": "l0_wallpaper", "tile_meters": 2.0, "tint": Color(1.00, 0.97, 0.86), "normal_scale": 1.0}
	var fi := {"id": "l0_carpet", "tile_meters": 0.8, "tint": Color(1.00, 0.98, 0.90), "normal_scale": 1.0}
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
	# 建筑五金件改成带 albedo/normal/AO 的 PBR，代替原来的纯色塑料块。
	# 这些几何走 Geom.Builder(want_tangents=false)，和 uv1_world_triplanar 是配套用法：
	# 三平面在世界坐标取 UV，不需要网格切线；薄条（踢脚 0.12m）用小 tile_meters
	# 才能在一根板上采到完整纹理，2 米平铺会退化成一块纯色。
	if str(def.get("id", "")) == "L1":
		# 可居区是仓库：踢脚、门扇偏冷灰的镀锌钢。
		_mats["trim"] = Geom.pbr_texture("green_metal_rust", 0.9, Color(0.66, 0.70, 0.74),
			{"normal_scale": 0.5, "roughness": 0.85})
		# 吊顶主龙骨：刷漆钢条，用浅色墙面贴图（细颗粒漆面）而不是锈铁贴图。
		# 锈铁贴图的平均反照率只有 0.25，6 厘米宽的条在灯下会直接黑成一根线。
		_mats["beam"] = Geom.pbr_texture("beige_wall_001", 1.1, Color(0.58, 0.60, 0.62),
			{"normal_scale": 0.35, "roughness": 0.60, "metallic": 0.0})
		_mats["door"] = Geom.pbr_texture("green_metal_rust", 1.4, Color(0.70, 0.74, 0.78),
			{"normal_scale": 0.6, "roughness": 0.80})
	else:
		# L0 踢脚：旧办公楼的深棕漆面踢脚。木地板贴图是饱和红棕，
		# 2 米平铺在 12 厘米高的踢脚上会被黄灯染成一条亮红边，
		# 换成拉毛混凝土（中性灰）再染暖棕，才是"脏旧深色踢脚"。
		_mats["trim"] = Geom.pbr_texture("brushed_concrete_04", 0.9, Color(0.56, 0.48, 0.38),
			{"normal_scale": 0.45, "roughness": 0.84, "metallic": 0.0})
		# 吊顶 T 型龙骨：刷漆钢条。纯色灰条在灯下是一根没有高光的塑料棍，
		# 换成细颗粒漆面贴图后，只有 6 厘米宽的边条也能看到磨损。
		_mats["beam"] = Geom.pbr_texture("concrete_slab_wall_02", 1.1, Color(0.72, 0.72, 0.71),
			{"normal_scale": 0.30, "roughness": 0.62, "metallic": 0.0})
		_mats["door"] = Geom.pbr_texture("wood", 1.4, Color(0.60, 0.42, 0.26),
			{"normal_scale": 0.6, "roughness": 0.82})
	# L5 旅馆墙裙：深胡桃木饰面，从踢脚线顶（0.12m）铺到腰线（1.03m）。
	# 上墙是米色壁纸，下墙是深木，一深一浅才把墙切成两截，走廊近看有尺度。
	if str(def.get("id", "")) == "L5":
		# 旅馆吊顶的 T 型龙骨换成深胡桃木：4.8 米层高下浅灰龙骨像一条条裂缝，
		# 深木格栅才是 1930 年代的井格天花。
		_mats["beam"] = Geom.pbr_texture("wood", 1.4, Color(0.24, 0.13, 0.08),
			{"normal_scale": 0.55, "roughness": 0.80})
		_mats["wainscot"] = Geom.pbr_texture("wood", 1.1, Color(0.36, 0.20, 0.11),
			{"normal_scale": 0.55, "roughness": 0.48, "metallic": 0.0})
		# 大楼梯的踏步面：米色石材。不走 plain_material —— 它按名字猜材质族，
		# "hotel_step" 猜不到就兜底成金属板，踏步会变成一块灰铁。
		_mats["step"] = Geom.pbr_texture("beige_wall_001", 1.4,
			Color(0.82, 0.78, 0.70), {"normal_scale": 0.25, "roughness": 0.62})
		# 踢脚、腰线、顶角线统一换成深胡桃木：浅色踢脚压在深色墙裙底下，
		# 会像墙裙浮在地上，一条深色收边才把上下两截收住。
		_mats["trim"] = Geom.pbr_texture("wood", 1.1, Color(0.30, 0.17, 0.10),
			{"normal_scale": 0.45, "roughness": 0.46, "metallic": 0.0})
		# 大堂吊灯的铜架：黄铜是 1930 年代酒店的标志金属。
		# "metal" 映射到 green_metal_rust，染金之后还是发绿；换成中性拉毛金属再染金。
		# 场景里没有反射探针，metallic 0.8 会把铜架渲染成近黑：
		# 降金属度、提粗糙度，让漫反射的金色撑起颜色。
		_mats["brass"] = Geom.pbr_texture("brushed_concrete", 0.45, Color(0.92, 0.70, 0.32),
			{"normal_scale": 0.30, "roughness": 0.42, "metallic": 0.25})
		# 挂画用现成的 19 世纪风景油画贴图。之前是纯色画布，
		# 暗光下就是一块深褐色板子，远看仍然像空相框。
		_mats["canvas"] = _hotel_canvas_material(
			"res://assets/models/interior/fancy_picture_frame_01/textures/fancy_picture_frame_01_canvas_diff_1k.jpg")
		_mats["picture_mat"] = Geom.plain_material("hotel_picture_mat",
			Color(0.88, 0.84, 0.72), 0.92)
		# 边框用暗金：酒红地毯上再压一圈酒红边等于没边，金色才分得开。
		_mats["rug_band"] = Geom.pbr_texture("poly_wool_herringbone", 0.55,
			Color(0.62, 0.44, 0.16), {"normal_scale": 0.45, "roughness": 0.86})
		# 大堂地毯：比满地人字纹更深一号的酒红，边上一圈黄铜压条。
		# 纹路按 1.0 米一铺，比地面那块 1.6 米的更细，才像单独一块毯子。
		# 墨绿地毯压酒红满铺：同一色系会和地面糊成一片，读不出"单独一块毯子"。
		_mats["rug"] = Geom.pbr_texture("poly_wool_herringbone", 0.55,
			Color(0.13, 0.21, 0.15), {"normal_scale": 0.45, "roughness": 0.93})
		# 吊灯灯泡：比荧光灯盘暗一档。走廊灯盘是 6.0 的自发光，
		# 吊灯上 16 个灯球用同样亮度会糊成一圈白块，整盏灯只剩光晕。
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.96, 0.90, 0.76)
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.emission_enabled = true
		bm.emission = Color(1.0, 0.86, 0.62)
		bm.emission_energy_multiplier = 1.5
		_mats["bulb"] = bm
	# 黑洞（拱洞深处）必须保持纯黑，不能上贴图。
	_mats["hole"] = Geom.plain_material("chunk_hole_l0", Color(0.025, 0.022, 0.018), 0.98)
	_mats["steel"] = Geom.pbr_texture("metal", 1.2, Color(0.62, 0.66, 0.70),
		{"normal_scale": 0.6, "roughness": 0.72})
	# 纸箱：瓦楞纸是压出纹路的木浆纸，用 L0 纸张贴图染成牛皮纸色，
	# 比一块 0.42/0.30/0.17 的纯色方块多出纸纤维和压痕。
	_mats["cardboard"] = Geom.pbr_texture("l0_paper", 0.55, Color(0.62, 0.46, 0.28),
		{"normal_scale": 0.45, "roughness": 0.96, "metallic": 0.0})
	# 管道是 L2 的标志性景物（Wikidot: "small pipes on the ceiling"），
	# 用锈 metal 贴图加正常凹凸，暗处也有金属高光，不再是死灰塑料管。
	_mats["pipe"] = Geom.pbr_texture("metal", 1.1, Color(0.52, 0.55, 0.58),
		{"normal_scale": 0.7, "roughness": 0.70})
	# 隔断：办公室半高隔墙，木饰面。原来用 beige_wall_001（光滑涂漆墙照片，
	# 几乎纯色）染深棕，远看就是一块纯色板；木纹贴图在 1.6 米平铺下
	# 有板材纹理和色差，近距离才像一堵真的隔断。
	_mats["partition"] = Geom.pbr_texture("wood", 1.6, Color(0.74, 0.62, 0.46),
		{"normal_scale": 0.65, "roughness": 0.86})
	_mats["fixture"] = _fixture_material()
	# 灯盘的深色铝框：白灯盘必须有边框，否则和天花板的白色糊成一片。
	# 铝框是 2 厘米的窄条，纯色会退化成一条死灰线；金属贴图能留下漆面颗粒。
	# 之前用 "metal"（映射到 green_metal_rust），染深之后边框是墨绿色，
	# 一圈绿框套着白灯盘很扎眼，换成中性拉毛金属。
	_mats["fixture_frame"] = Geom.pbr_texture("brushed_concrete", 0.8, Color(0.30, 0.29, 0.27),
		{"normal_scale": 0.4, "roughness": 0.50, "metallic": 0.25})
	_mats["stain"] = _stain_material()
	# 内装细节（墙角护条、插座、通风口、线管）用的三种小件材质。
	# 这些小件尺寸只有几厘米，tile_meters 必须跟着缩小，否则三平面投影
	# 在一个插座面板上只采到贴图的一小块纯色。
	_mats["detail_metal"] = Geom.pbr_texture("brushed_concrete_04", 0.55, Color(0.70, 0.72, 0.74),
		{"normal_scale": 0.40, "roughness": 0.50, "metallic": 0.0})
	_mats["detail_dark"] = Geom.pbr_texture("metal", 0.45, Color(0.16, 0.155, 0.15),
		{"normal_scale": 0.40, "roughness": 0.58, "metallic": 0.30})
	_mats["detail_plate"] = Geom.pbr_texture("beige_wall_001", 0.35, Color(0.80, 0.78, 0.72),
		{"normal_scale": 0.25, "roughness": 0.70, "metallic": 0.0})
	_mats["peel"] = Fitout.peel_material()

func _pbr(info: Dictionary) -> Material:
	var extra := {}
	if info.has("normal_scale"):
		extra["normal_scale"] = info["normal_scale"]
	if info.has("roughness"):
		extra["roughness"] = info["roughness"]
	if bool(info.get("tint_raw", false)):
		extra["tint_raw"] = true
	var tint: Color = info.get("tint", Color.WHITE)
	return Geom.pbr_texture(str(info.get("id", "concrete_slab_wall_02")),
		float(info.get("tile_meters", 2.0)), tint, extra)

func _fixture_material() -> StandardMaterial3D:
	# LOOK5 荧光灯漫射罩：unshaded（不参与光照，永远按自己的亮度出图）+
	# 自发光 2.2。HDR 值约 3.1，稳过 glow 阈值 1.0，才有灯盘周围的光晕；
	# 旧版 2.4 全部被 ACES 压到 0.9 上下，看起来就是一块白塑料。
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.90, 0.88, 0.82)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = Color(1.0, 0.93, 0.78)
	m.emission_energy_multiplier = 6.0
	return m

func _stain_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	# 地面潮斑用离线烘焙的软边污渍贴图：纯色半透明面片是个硬边方块，
	# 在低角度看过去像一块贴在地上的灰纸。贴图自带柔边，边缘才化得开。
	var p := "res://assets/textures/decals/Leaking001/stain.png"
	if ResourceLoader.exists(p):
		m.albedo_texture = load(p)
		m.albedo_color = Color(0.090, 0.078, 0.062, 0.55)
	else:
		m.albedo_color = Color(0.055, 0.050, 0.045, 0.30)
	m.roughness = 0.28
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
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
		var info: Dictionary = active[v]
		var info_data = info.get("data")
		var outdoor: bool = info_data != null and info_data.has_terrain()
		# 室外层的雾和地形本身就挡住了远处的灯；全部 25 块都点亮更自然，
		# 也避免洞穴里走到外圈突然一片死黑。
		var inner := d <= (WINDOW_R if outdoor else LIGHT_INNER_R)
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
