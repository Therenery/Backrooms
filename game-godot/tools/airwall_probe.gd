extends SceneTree
## 空气墙诊断（一次性工具，修完可删）
##
## 用法：
##   godot --headless --path . --script res://tools/airwall_probe.gd
##   godot --headless --path . --script res://tools/airwall_probe.gd -- --only=L0,L1
##
## 做两件事：
##   A. 遍历关卡里所有碰撞体，算出世界 AABB，看有没有可见网格盖住它（容差 0.25m）。
##      没有网格盖住的就是"看不见但挡路"的嫌疑碰撞体。
##      A2 另查一种：盒子整体盖得住，但四个侧面比模型胖出一圈（>0.30m）。
##      这种在 85% 覆盖率判据下能过，玩家却会提前半米撞停。
##   B. 在玩家可行走高度 y = 0.2 / 0.9 / 1.7 上按 0.5m 网格取点，做形状查询。
##      被挡住、且周围 0.6m 内没有竖直网格（地板/天花板这类大平板不算）的点，
##      按相邻关系聚成簇，报簇中心、范围和遮挡体。
##
## 只看玩家真正会撞到的东西：查询掩码用 LAYER_WORLD（玩家的 collision_mask 就是它）。
##
## 无限层只查原点那一块：拼贴副本是同一份几何平移出来的，
## 原点块没问题，副本就不会有问题（诊断时把 tile_r 设成 0，省掉重复生成）。

const LAYER_WORLD := 1
# prop_batch.gd 给批量道具的碰撞体设的掩码（玩家 2 | 实体 4）。
# 这里写死数字，不引 Geom：--script 模式下解析 Geom 这个 class_name 会在
# autoload 注册之前把 props.gd 整条依赖链拉起来编译，报 "Identifier not found: L"。
const MASK_PROP_BATCH := 6
const TOL := 0.25          # 网格覆盖容差（米）
const NEAR := 0.6          # 采样点周围多远算"有东西看得见"
const STEP := 0.5          # 采样网格间距
const HEIGHTS := [0.2, 0.9, 1.7]
const BUCKET := 4.0        # 网格 AABB 的粗分桶边长
const MAX_LINES := 40      # 每层最多打印多少条

var _ids: Array = []
var _only := PackedStringArray()
var _plant := false        # 自检：在出生点前埋一个隐形盒子，确认探针能抓到
var _i := 0
var _state := 0
var _wait := 0
var _lv: Node3D = null
var _t0 := 0
var _sum := {"a": 0, "a_bad": 0, "b": 0, "b_bad": 0, "clusters": 0, "mis": 0, "bound": 0, "fat": 0}
var _table: Array = []
var _bad_mesh := 0

func _process(_delta: float) -> bool:
	match _state:
		0:
			if not _boot():
				return true
			_state = 1
		1:
			if _i >= _ids.size():
				_summary()
				quit(0)
				return true
			_spawn_level(str(_ids[_i]))
			_state = 2
			_wait = 0
		2:
			_wait += 1
			if _wait >= 3:
				_probe(str(_ids[_i]))
				_state = 3
		3:
			if _lv != null and is_instance_valid(_lv):
				_lv.free()
			_lv = null
			_i += 1
			_state = 1
	return false

func _boot() -> bool:
	var db = root.get_node_or_null("Levels")
	if db == null:
		print("autoload Levels 缺失")
		quit(1)
		return false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7).split(",")
		elif a == "--plant":
			_plant = true
	for id in db.all_ids(true, true):
		if _only.is_empty() or _only.has(str(id)):
			_ids.append(str(id))
	print("==== 空气墙诊断 ====")
	print("待查层级 %d 个：%s" % [_ids.size(), ", ".join(_ids)])
	print("判据：A=碰撞体没有可见网格盖住(体素覆盖率<85%%，容差%.2fm)" % TOL)
	print("      B=可行走高度被挡、且挡住它的东西没有可见网格（聚成簇）")
	return true

func _spawn_level(id: String) -> void:
	var db = root.get_node_or_null("Levels")
	var def: Dictionary = db.get_def(id).duplicate(true)
	# 拼贴副本不参与诊断，省掉几十次重复生成
	def["tile_r"] = 0
	_t0 = Time.get_ticks_msec()
	_bad_mesh = 0
	_lv = Node3D.new()
	_lv.set_script(load("res://scripts/world/level.gd"))
	# 必须先 setup 再进树：进树就会触发 _ready，_ready 里要读 def 决定
	# 要不要拼贴、撒补给。顺序反了就是拿空 def 生成一遍，跟游戏里不是同一个场景。
	_lv.setup(def, 20240928)
	if _plant:
		var b := StaticBody3D.new()
		b.collision_layer = LAYER_WORLD
		b.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(1.2, 2.0, 1.2)
		cs.shape = bx
		cs.position = Vector3(0, 1.0, 0)
		b.add_child(cs)
		b.position = _lv.get_spawn() + Vector3(1.2, 0, 0)
		_lv.add_child(b)
		# 第二个自检：看得见的 0.8m 立方体，碰撞盒给到 1.4m。
		# 用来确认 A2（盒面悬空）真的能抓到"碰撞盒比模型胖一圈"。
		var fat := StaticBody3D.new()
		fat.collision_layer = LAYER_WORLD
		fat.collision_mask = 0
		var fcs := CollisionShape3D.new()
		var fbx := BoxShape3D.new()
		fbx.size = Vector3(1.4, 1.4, 1.4)
		fcs.shape = fbx
		fcs.position = Vector3(0, 0.7, 0)
		fat.add_child(fcs)
		var fmi := MeshInstance3D.new()
		var fmesh := BoxMesh.new()
		fmesh.size = Vector3(0.8, 0.8, 0.8)
		fmi.mesh = fmesh
		fmi.position = Vector3(0, 0.4, 0)
		fat.add_child(fmi)
		fat.position = _lv.get_spawn() + Vector3(-1.6, 0, 0)
		_lv.add_child(fat)
	print("  [spawn] setup 完成，进树")
	root.add_child(_lv)
	print("  [spawn] 进树完成")

# ---------------------------------------------------------------- 收集
func _collect() -> Dictionary:
	var meshes: Array = []     # AABB
	var vert: Array = []       # 该网格算不算"竖直遮挡物"
	var buckets: Dictionary = {}
	var big: Array = []        # 比一个桶还大的网格（整层地面/整面墙），线性扫
	_walk(_lv, Transform3D(), meshes, vert, buckets, big)
	return {"m": meshes, "v": vert, "b": buckets, "big": big}

func _walk(n: Node, _xf: Transform3D, meshes: Array, vert: Array, buckets: Dictionary, big: Array) -> void:
	if n != _lv and str(n.name).begins_with("Tile_"):
		return
	if n is MultiMeshInstance3D:
		var mmi := n as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.is_visible_in_tree():
			var m: Mesh = mmi.multimesh.mesh
			var la := m.get_aabb()
			for k in range(mmi.multimesh.instance_count):
				var xf: Transform3D = mmi.global_transform * mmi.multimesh.get_instance_transform(k)
				_add_mesh(xf * la, meshes, vert, buckets, big)
	elif n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null and mi.is_visible_in_tree():
			_add_mesh(mi.global_transform * mi.get_aabb(), meshes, vert, buckets, big)
	for c in n.get_children():
		_walk(c, _xf, meshes, vert, buckets, big)

func _add_mesh(a: AABB, meshes: Array, vert: Array, buckets: Dictionary, big: Array) -> void:
	# 防御：个别网格（空网格、蒙皮网格）会给出 NaN/INF 的 AABB，
	# 拿它去算分桶范围会得到天文数字的循环次数，直接把进程撑爆。
	if not _finite(a):
		_bad_mesh += 1
		return
	if a.size.x <= 0.001 or a.size.y <= 0.001 or a.size.z <= 0.001:
		return
	if a.size.x > 2000.0 or a.size.y > 2000.0 or a.size.z > 2000.0:
		_bad_mesh += 1
		return
	# 地板/天花板这种又薄又大的水平板不算遮挡物：
	# 否则任何一个采样点脚下都"有网格"，永远查不出空气墙。
	var slab := a.size.y < 0.4 and a.size.x * a.size.z > 4.0
	var idx := meshes.size()
	meshes.append(a)
	vert.append(not slab)
	# 跨度超过一个桶的网格不进桶：整层地面、整面合并墙这类，
	# 塞进桶里会写几十万个桶，内存直接爆掉。它们数量很少，查询时线性扫就行。
	if a.size.x > BUCKET or a.size.y > BUCKET or a.size.z > BUCKET:
		big.append(idx)
		return
	var mn := Vector3i(floori(a.position.x / BUCKET), floori(a.position.y / BUCKET), floori(a.position.z / BUCKET))
	var mx := Vector3i(floori(a.end.x / BUCKET), floori(a.end.y / BUCKET), floori(a.end.z / BUCKET))
	for x in range(mn.x, mx.x + 1):
		for y in range(mn.y, mx.y + 1):
			for z in range(mn.z, mx.z + 1):
				var key := Vector3i(x, y, z)
				if not buckets.has(key):
					buckets[key] = []
				(buckets[key] as Array).append(idx)

## 尺寸差太远的网格不参与比对。
##
## 合并后的墙/地/顶是一个网格，它的 AABB 罩住整个关卡。如果允许它来"盖住"
## 一个 1 米见方的小盒子，那关里所有隐形碰撞体都会被判成"有视觉"，什么都查不出来。
## 反过来，碰撞体自己就是从合并网格生成的，两者尺寸本来就一致，不会误伤。
func _comparable(a: AABB, m: AABB) -> bool:
	return m.size.x <= a.size.x * 4.0 + 1.0 		and m.size.y <= a.size.y * 4.0 + 1.0 		and m.size.z <= a.size.z * 4.0 + 1.0

## 只看俯视投影：这个碰撞体在水平方向上有没有被可见网格盖住。
##
## 长桌、书架这类家具的碰撞盒是实心的，中间那层其实是空的（只有桌布和四条腿），
## 按体积采样必然判成"没盖住"。但玩家看得见桌子，不会觉得那是空气墙。
## 所以体积覆盖不过的，再退一步看俯视投影：投影盖住了就算家具，只是高度对不齐。
func _cover_xz(a: AABB, data: Dictionary) -> float:
	var wide := AABB(a.position - Vector3(0, 4.0, 0), a.size + Vector3(0, 8.0, 0))
	var cands := _cand(wide, data)
	var cell := 0.25
	var nx := maxi(1, ceili(a.size.x / cell))
	var nz := maxi(1, ceili(a.size.z / cell))
	while nx * nz > 2500:
		cell *= 2.0
		nx = maxi(1, ceili(a.size.x / cell))
		nz = maxi(1, ceili(a.size.z / cell))
	var step := Vector3(a.size.x / float(nx), 0.0, a.size.z / float(nz))
	var hit := 0
	for ix in range(nx):
		for iz in range(nz):
			var qx := a.position.x + (float(ix) + 0.5) * step.x
			var qz := a.position.z + (float(iz) + 0.5) * step.z
			for idx in cands:
				var m: AABB = data["m"][idx]
				if not _comparable(a, m):
					continue
				if qx >= m.position.x - TOL and qx <= m.end.x + TOL 						and qz >= m.position.z - TOL and qz <= m.end.z + TOL:
					hit += 1
					break
	return float(hit) / float(nx * nz)

## 俯视对得上的那些网格，Y 方向合起来占多高。返回 [min, max]。
## 用来区分两种情况：
##   家具的实心碰撞盒 —— 俯视对得上，Y 范围也对得上，只是中间是空的（正常）
##   碰撞盒整体飘在物体上方 —— 俯视对得上，Y 范围差了一大截（错位）
func _y_span(a: AABB, data: Dictionary) -> Array:
	var wide := AABB(a.position - Vector3(0, 6.0, 0), a.size + Vector3(0, 12.0, 0))
	var mn := INF
	var mx := -INF
	for idx in _cand(wide, data):
		var m: AABB = data["m"][idx]
		if not _comparable(a, m):
			continue
		# XZ 有重叠才算
		if m.position.x > a.end.x + TOL or m.end.x < a.position.x - TOL:
			continue
		if m.position.z > a.end.z + TOL or m.end.z < a.position.z - TOL:
			continue
		mn = minf(mn, m.position.y)
		mx = maxf(mx, m.end.y)
	return [mn, mx]

## 可见地面的 XZ 范围。只统计顶部贴近地面的网格（地板、地面盒），
## 墙面（end.y 到墙高）和天花板不算。用来判断一堵高墙是站在地图边上，
## 还是戳进了场地中间。
func _ground_rect(data: Dictionary) -> Rect2:
	# 取面积最大的那一块低矮网格当地面。不做并集：远景的山脊、路肩也会
	# 落在 0 米附近，一并进来会把地面范围撑大，边界墙反而显得"插进场地里"。
	var r := Rect2()
	var best := 0.0
	for m in data["m"]:
		var a: AABB = m
		if absf(a.end.y) > 1.0:
			continue
		var area := a.size.x * a.size.z
		if area < 4.0 or area <= best:
			continue
		best = area
		r = Rect2(a.position.x, a.position.z, a.size.x, a.size.z)
	return r

## 点到这块地面边框的距离。贴着边（tol 以内）说明墙是围在地图外面的。
func _near_edge(p: Vector3, r: Rect2, tol: float) -> bool:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return true
	var d := minf(minf(absf(p.x - r.position.x), absf(p.x - r.end.x)),
		minf(absf(p.z - r.position.y), absf(p.z - r.end.y)))
	return d <= tol

## 一堵 40m 高的隐形墙算不算"围在地图边上"。
## 完全落在地面之外的算边界（玩家根本走不到）；压在地面边缘 2m 以内的算边界；
## 插进地面内部的算空气墙 —— 玩家在看得见的地上走，会撞到一堵看不见的墙。
func _wall_ok(a: AABB, ground: Rect2) -> bool:
	if ground.size.x <= 0.0 or ground.size.y <= 0.0:
		return true
	var r := Rect2(a.position.x, a.position.z, a.size.x, a.size.z)
	if not ground.intersects(r):
		return true
	return _near_edge(a.get_center(), ground, 2.0)

func _finite(a: AABB) -> bool:
	var v := a.position
	var s := a.size
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z) 		and is_finite(s.x) and is_finite(s.y) and is_finite(s.z)

func _cand(a: AABB, data: Dictionary) -> Array:
	if not _finite(a):
		return []
	var buckets: Dictionary = data["b"]
	var out := {}
	for idx in data["big"]:
		out[idx] = true
	var mn := Vector3i(floori(a.position.x / BUCKET), floori(a.position.y / BUCKET), floori(a.position.z / BUCKET))
	var mx := Vector3i(floori(a.end.x / BUCKET), floori(a.end.y / BUCKET), floori(a.end.z / BUCKET))
	for x in range(mn.x, mx.x + 1):
		for y in range(mn.y, mx.y + 1):
			for z in range(mn.z, mx.z + 1):
				var key := Vector3i(x, y, z)
				if buckets.has(key):
					for idx in buckets[key]:
						out[idx] = true
	return out.keys()

## 这个 AABB 有没有被可见网格盖住。
##
## 不能要求"某一个网格把整个盒子包住"：下载来的模型常被拆成好几个表面
## （书架的框、隔板、背板各一份），单看任何一份都盖不住整个碰撞盒，
## 合起来却严丝合缝。所以这里按 0.25m 体素采样，看有多大比例的采样点
## 落在候选网格的 AABB 里。低于 85% 就算"看不见"：剩下的 15% 留给
## 碰撞盒比模型略大一圈的正常情况，超过就是错位或者明显超尺寸。
func _covered(a: AABB, data: Dictionary) -> bool:
	if a.size.x <= 0.0 or a.size.y <= 0.0 or a.size.z <= 0.0:
		return true
	var cands := _cand(a, data)
	if cands.is_empty():
		return false
	for idx in cands:
		if _comparable(a, data["m"][idx]) and (data["m"][idx] as AABB).grow(TOL).encloses(a):
			return true
	# 体素采样。盒子太大就放大体素，别让采样点数失控。
	var cell := 0.25
	var nx := maxi(1, ceili(a.size.x / cell))
	var ny := maxi(1, ceili(a.size.y / cell))
	var nz := maxi(1, ceili(a.size.z / cell))
	while nx * ny * nz > 4096:
		cell *= 2.0
		nx = maxi(1, ceili(a.size.x / cell))
		ny = maxi(1, ceili(a.size.y / cell))
		nz = maxi(1, ceili(a.size.z / cell))
	var step := Vector3(a.size.x / float(nx), a.size.y / float(ny), a.size.z / float(nz))
	var hit := 0
	for ix in range(nx):
		for iy in range(ny):
			for iz in range(nz):
				var q := a.position + Vector3(
					(float(ix) + 0.5) * step.x,
					(float(iy) + 0.5) * step.y,
					(float(iz) + 0.5) * step.z)
				for idx in cands:
					if not _comparable(a, data["m"][idx]):
						continue
					if (data["m"][idx] as AABB).grow(TOL).has_point(q):
						hit += 1
						break
	return float(hit) / float(nx * ny * nz) >= 0.85

## 点到最近"竖直遮挡物"的距离；没有就返回 INF
func _near_vert(p: Vector3, data: Dictionary) -> float:
	var best := INF
	var r := int(ceil(NEAR / BUCKET))
	var c := Vector3i(floori(p.x / BUCKET), floori(p.y / BUCKET), floori(p.z / BUCKET))
	for x in range(c.x - r, c.x + r + 1):
		for y in range(c.y - r, c.y + r + 1):
			for z in range(c.z - r, c.z + r + 1):
				var key := Vector3i(x, y, z)
				if not data["b"].has(key):
					continue
				for idx in data["b"][key]:
					if not data["v"][idx]:
						continue
					var m: AABB = data["m"][idx]
					var q := Vector3(
						clampf(p.x, m.position.x, m.end.x),
						clampf(p.y, m.position.y, m.end.y),
						clampf(p.z, m.position.z, m.end.z))
					best = minf(best, p.distance_to(q))
	# 跨度超过一个桶的网格（合并后的整面墙、大地板）不进桶，这里单独线性扫。
	# 忘了这一步的话，贴着这种大网格站的点会算出 INF，被误判成"周围什么都没有"。
	for idx in data["big"]:
		if not data["v"][idx]:
			continue
		var mb: AABB = data["m"][idx]
		var qb := Vector3(
			clampf(p.x, mb.position.x, mb.end.x),
			clampf(p.y, mb.position.y, mb.end.y),
			clampf(p.z, mb.position.z, mb.end.z))
		best = minf(best, p.distance_to(qb))
	return best

# ---------------------------------------------------------------- 碰撞体 AABB
## 盒子是不是正对着世界轴。转过角度的门板量出来是外扩的 AABB，不能用这个判据。
func _axis_aligned(cs: CollisionShape3D) -> bool:
	var b := cs.global_transform.basis
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var d := absf(b.x.dot(axis)) + absf(b.y.dot(axis)) + absf(b.z.dot(axis))
		if absf(d - 1.0) > 0.01:
			return false
	return true

## 四个侧面按 0.25m 取点，算有多少比例离最近的竖直网格超过 0.30m。
## 正常家具的盒子跟模型一样大，比例接近 0；盒子写大了，这一面就整片悬空。
func _face_far(a: AABB, data: Dictionary) -> float:
	var cell := 0.25
	var ys: Array = []
	for h in HEIGHTS:
		if h > a.position.y + 0.05 and h < a.end.y - 0.05:
			ys.append(float(h))
	if ys.is_empty():
		ys.append((a.position.y + a.end.y) * 0.5)
	var far := 0
	var total := 0
	var faces := [
		[Vector3(a.position.x - 0.02, 0, 0), Vector3(0, 0, 1), a.size.z, a.position.z],
		[Vector3(a.end.x + 0.02, 0, 0), Vector3(0, 0, 1), a.size.z, a.position.z],
		[Vector3(0, 0, a.position.z - 0.02), Vector3(1, 0, 0), a.size.x, a.position.x],
		[Vector3(0, 0, a.end.z + 0.02), Vector3(1, 0, 0), a.size.x, a.position.x],
	]
	for f in faces:
		var base: Vector3 = f[0]
		var along: Vector3 = f[1]
		var span: float = f[2]
		var start: float = f[3]
		var n := maxi(1, ceili(span / cell))
		for k in range(n + 1):
			var t := start + minf(float(k) * cell, span)
			for y in ys:
				var p: Vector3 = base + along * t
				p.y = float(y)
				total += 1
				if _near_vert(p, data) > 0.30:
					far += 1
	return float(far) / float(maxi(total, 1))

func _shape_aabb(cs: CollisionShape3D) -> AABB:
	var s := cs.shape
	if s == null:
		return AABB()
	var local := AABB()
	if s is BoxShape3D:
		local = AABB(-s.size * 0.5, s.size)
	elif s is SphereShape3D:
		local = AABB(Vector3.ONE * -s.radius, Vector3.ONE * s.radius * 2.0)
	elif s is CapsuleShape3D:
		var h: float = s.height * 0.5
		local = AABB(Vector3(-s.radius, -h, -s.radius), Vector3(s.radius * 2.0, s.height, s.radius * 2.0))
	elif s is CylinderShape3D:
		var h2: float = s.height * 0.5
		local = AABB(Vector3(-s.radius, -h2, -s.radius), Vector3(s.radius * 2.0, s.height, s.radius * 2.0))
	elif s is ConcavePolygonShape3D:
		var faces: PackedVector3Array = s.get_faces()
		if faces.is_empty():
			return AABB()
		var mn := faces[0]
		var mx := faces[0]
		for v in faces:
			mn = mn.min(v)
			mx = mx.max(v)
		local = AABB(mn, mx - mn)
	elif s is ConvexPolygonShape3D:
		var pts: PackedVector3Array = s.points
		if pts.is_empty():
			return AABB()
		var mn2 := pts[0]
		var mx2 := pts[0]
		for v in pts:
			mn2 = mn2.min(v)
			mx2 = mx2.max(v)
		local = AABB(mn2, mx2 - mn2)
	else:
		local = AABB(Vector3.ONE * -0.5, Vector3.ONE)
	return cs.global_transform * local

func _body_aabb(body: Node) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [body]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionShape3D:
			var a := _shape_aabb(n)
			if a.size.length() > 0.0:
				out = a if first else out.merge(a)
				first = false
		for c in n.get_children():
			stack.append(c)
	return out

func _desc(n: Node) -> String:
	var parts: Array = []
	var cur := n
	var guard := 0
	while cur != null and cur != _lv and guard < 4:
		var nm := str(cur.name)
		parts.append(nm if nm != "" else cur.get_class())
		cur = cur.get_parent()
		guard += 1
	return "<-".join(parts)

## 调试用：离这个 AABB 最近的 3 个网格，看覆盖判定为什么没过
func _near_list(a: AABB, data: Dictionary) -> String:
	var best: Array = []
	var c0 := a.get_center()
	for i in range((data["m"] as Array).size()):
		var m: AABB = data["m"][i]
		if not _comparable(a, m):
			continue
		var p2 := Vector3(
			clampf(c0.x, m.position.x, m.end.x),
			clampf(c0.y, m.position.y, m.end.y),
			clampf(c0.z, m.position.z, m.end.z))
		best.append([c0.distance_to(p2), m])
	best.sort_custom(func(x, y): return x[0] < y[0])
	var out: Array = []
	for k in range(mini(3, best.size())):
		out.append("[%.2fm %s]" % [best[k][0], _fmt_aabb(best[k][1])])
	return " ".join(out)

## PropBatch 造出来的碰撞体：直接挂在层级下、单形状、子树里没有任何网格。
## 它们的可见外观是 MultiMesh，而 --headless 的假渲染器读不回 MultiMesh 的
## 实例变换（读出来全是单位矩阵），所以这里只能按"有视觉"处理。
## 视觉和碰撞在 prop_batch.gd 里是用同一个 xfs 数组生成的，不会只有一边。
func _is_batch_body(body: Node) -> bool:
	if body == null or not (body is StaticBody3D):
		return false
	if body.get_parent() != _lv:
		return false
	if int((body as CollisionObject3D).collision_mask) != MASK_PROP_BATCH:
		return false
	if body.get_child_count() != 1 or not (body.get_child(0) is CollisionShape3D):
		return false
	var st: Array = [body]
	while not st.is_empty():
		var n: Node = st.pop_back()
		if n is MeshInstance3D:
			return false
		for c in n.get_children():
			st.append(c)
	return true

func _fmt_aabb(a: AABB) -> String:
	return "pos=(%.2f,%.2f,%.2f) size=(%.2f,%.2f,%.2f)" % [
		a.position.x, a.position.y, a.position.z, a.size.x, a.size.y, a.size.z]

# ---------------------------------------------------------------- 主诊断
func _probe(id: String) -> void:
	var data := _collect()
	print("  [probe] 网格 %d 个，分桶 %d 个，异常网格 %d 个" % [
		(data["m"] as Array).size(), (data["b"] as Dictionary).size(), _bad_mesh])
	var space: PhysicsDirectSpaceState3D = _lv.get_world_3d().direct_space_state
	var lines_a: Array = []
	var lines_b: Array = []
	var n_a := 0
	var n_bad_a := 0
	var n_skip := 0          # 玩家碰不到（地下/天花板以上）的，只计数不细报
	var n_bound := 0         # 刻意的地图边界墙
	var n_batch := 0         # PropBatch 批量道具（headless 读不到 MultiMesh 位置）
	var n_misaligned := 0    # 碰撞盒飘在模型上方，玩家会在半空被挡住
	var n_taller := 0        # 模型比碰撞盒高（靠背、桌腿），能穿过去，不挡路
	var n_solid := 0         # 实心碰撞盒（家具常规做法，正常）
	var lines_m: Array = []
	var lines_fat: Array = []
	var n_fat := 0           # 碰撞盒侧面比网格胖出一圈
	var n_fat_checked := 0   # 实际量过侧面的盒子数（含正常的）
	var cover_cache := {}
	var wall_h: float = float(_lv.wall_h)
	var ground := _ground_rect(data)

	# ---- A. 碰撞体逐个查覆盖
	var stack: Array = [_lv]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionShape3D and (n as CollisionShape3D).shape != null:
			var body := n.get_parent()
			while body != null and not (body is CollisionObject3D):
				body = body.get_parent()
			# Area3D 是触发区，不挡人，不参与空气墙统计
			if body != null and not (body is Area3D) and int((body as CollisionObject3D).collision_layer) & LAYER_WORLD != 0:
				n_a += 1
				var a := _shape_aabb(n)
				# A2：盒子的侧面是不是比看得见的模型胖出一圈。
				# 覆盖率判据对"整块盒子比模型大 30 厘米"不敏感（85% 还是能过），
				# 但玩家会提前撞停。这里直接量四个侧面到最近网格的距离。
				if n.shape is BoxShape3D and not _is_batch_body(body) \
						and a.size.y >= 0.4 and a.size.y < 10.0 \
						and a.end.y > 0.1 and a.position.y < wall_h \
						and _axis_aligned(n):
					n_fat_checked += 1
					var fr := _face_far(a, data)
					if fr > 0.35:
						n_fat += 1
						lines_fat.append("    [A2] %s  %s  侧面 %.0f%% 离网格 >0.30m  %s" % [
							_desc(body), _fmt_aabb(a), fr * 100.0, _near_list(a, data)])
				if not _covered(a, data):
					if _is_batch_body(body):
						n_batch += 1
					elif a.end.y < 0.1 or a.position.y > wall_h + 0.1:
						n_skip += 1
					elif a.size.y >= 10.0 and _wall_ok(a, ground):
						# 40m 高的隐形墙只有 _add_boundary_walls 会建。贴着可见地面
						# 边缘的算地图边界，戳进场地中间的仍然记成空气墙。
						n_bound += 1
					elif _cover_xz(a, data) >= 0.85:
						var ys: Array = _y_span(a, data)
						var gap_up := a.position.y - float(ys[0])   # 碰撞盒底比模型底高多少
						var gap_dn := float(ys[1]) - a.end.y        # 模型顶比碰撞盒顶高多少
						if gap_up > 0.35:
							n_misaligned += 1
							lines_m.append("    [A-浮空] %s  %s  形状=%s  网格Y=%.2f..%.2f  %s" % [
								_desc(body), _fmt_aabb(a), n.shape.get_class(),
								float(ys[0]), float(ys[1]), _near_list(a, data)])
						elif gap_dn > 0.35:
							# 模型比碰撞盒高，玩家能贴着走过去，不会撞到看不见的东西
							n_taller += 1
						else:
							n_solid += 1
					else:
						n_bad_a += 1
						lines_a.append("    [A] %s  %s  形状=%s  %s" % [
							_desc(body), _fmt_aabb(a), n.shape.get_class(), _near_list(a, data)])
		for c in n.get_children():
			stack.append(c)

	# ---- B. 可行走高度点查询
	#
	# 只在"有可能被挡住"的地方取点：把每个碰撞体的 AABB 投到 0.5m 网格上，
	# 取落在盒子里的格点。空地上不可能被挡，没必要一格格扫。
	# 整层合并出来的墙/地/顶（XZ 投影大于 400 平米）不参与：它们本来就是
	# 同一份网格生成的碰撞，A 段已经核对过，再按 AABB 铺点等于把整层扫一遍。
	var grid := {}      # Vector3i -> true
	var stack2: Array = [_lv]
	while not stack2.is_empty():
		var n2: Node = stack2.pop_back()
		if n2 is CollisionShape3D and (n2 as CollisionShape3D).shape != null:
			var body2 := n2.get_parent()
			while body2 != null and not (body2 is CollisionObject3D):
				body2 = body2.get_parent()
			if body2 != null and not (body2 is Area3D) and int((body2 as CollisionObject3D).collision_layer) & LAYER_WORLD != 0:
				var a2 := _shape_aabb(n2)
				if a2.end.y > 0.0 and a2.position.y < wall_h and a2.size.x * a2.size.z <= 400.0:
					var gx0 := ceili(a2.position.x / STEP - 0.5)
					var gx1 := floori(a2.end.x / STEP - 0.5)
					var gz0 := ceili(a2.position.z / STEP - 0.5)
					var gz1 := floori(a2.end.z / STEP - 0.5)
					for gx in range(gx0, gx1 + 1):
						for gz in range(gz0, gz1 + 1):
							for hi in range(HEIGHTS.size()):
								var y := float(HEIGHTS[hi])
								if y < a2.position.y or y > a2.end.y:
									continue
								grid[Vector3i(gx, hi, gz)] = true
		for c in n2.get_children():
			stack2.append(c)

	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.18
	params.shape = sphere
	params.collision_mask = LAYER_WORLD
	params.collide_with_areas = false
	params.collide_with_bodies = true
	var bad := {}       # Vector3i -> true
	var info := {}      # Vector3i -> String（遮挡体描述）
	var n_b := 0
	for gk in grid.keys():
		var p := Vector3((float(gk.x) + 0.5) * STEP, float(HEIGHTS[gk.y]), (float(gk.z) + 0.5) * STEP)
		n_b += 1
		params.transform = Transform3D(Basis(), p)
		var hits := space.intersect_shape(params, 4)
		if hits.is_empty():
			continue
		var near := _near_vert(p, data)
		var blocker_desc := ""
		var uncovered := false
		var all_ok := true
		var only_boundary := true
		var any_batch := false
		for h in hits:
			var col = h.get("collider")
			if col == null or not is_instance_valid(col):
				continue
			var key2: int = col.get_instance_id()
			if not cover_cache.has(key2):
				var ba := _body_aabb(col)
				var ok2 := _is_batch_body(col) or _covered(ba, data) or _cover_xz(ba, data) >= 0.85
				var bound2 := false
				# 40 米高的隐形墙，只有贴着可见地面边缘才算刻意的地图边界
				if ba.size.y >= 10.0 and _wall_ok(ba, ground):
					ok2 = true
					bound2 = true
				cover_cache[key2] = {"ok": ok2, "d": _desc(col), "a": ba, "bound": bound2,
					"batch": _is_batch_body(col)}
			var ci: Dictionary = cover_cache[key2]
			if blocker_desc == "":
				blocker_desc = "%s %s" % [ci["d"], _fmt_aabb(ci["a"])]
			if bool(ci.get("batch", false)):
				any_batch = true
			if not bool(ci["ok"]):
				uncovered = true
				all_ok = false
			if not bool(ci.get("bound", false)):
				only_boundary = false
		# 第二种判据：人确实被挡住，可是周围 0.6m 内没有任何竖直网格。
		# 这抓的是"碰撞盒比模型大出一圈"——整体覆盖率仍然很高，A 段查不出来，
		# 但玩家会在离墙半米的地方撞停。刻意摆在地面边缘的边界墙不算。
		# 批量道具也不算：headless 读不回 MultiMesh 的实例位置，网格全堆在原点，
		# 拿它当参照只会得到一堆假阳性。
		var far_off := near > NEAR and all_ok and not only_boundary and not any_batch
		if uncovered or far_off:
			bad[gk] = true
			if not info.has(gk):
				info[gk] = "%s；最近竖直网格 %.2fm；%s" % [
					"遮挡体无网格覆盖" if uncovered else "遮挡体离网格太远",
					near, blocker_desc]
	var n_bad_b := bad.size()

	# ---- 聚簇
	var clusters := _cluster(bad)
	for cl in clusters:
		var members: Array = cl["pts"]
		var mn := Vector3.INF
		var mx := -Vector3.INF
		for gk in members:
			var p2 := Vector3((float(gk.x) + 0.5) * STEP, float(HEIGHTS[gk.y]), (float(gk.z) + 0.5) * STEP)
			mn = mn.min(p2)
			mx = mx.max(p2)
		var center := (mn + mx) * 0.5
		var sample_key: Vector3i = members[0]
		lines_b.append("    [B] 簇 %d：%d 点  中心=(%.2f,%.2f,%.2f)  范围 x[%.1f..%.1f] z[%.1f..%.1f]  %s" % [
			clusters.find(cl) + 1, members.size(), center.x, center.y, center.z,
			mn.x, mx.x, mn.z, mx.z, str(info.get(sample_key, ""))])

	var ms := Time.get_ticks_msec() - _t0
	print("---- %s (%s)  %.1fs  地面 x[%.1f..%.1f] z[%.1f..%.1f]" % [
		id, str(_lv.def.get("builder", "?")), float(ms) / 1000.0,
		ground.position.x, ground.end.x, ground.position.y, ground.end.y])
	print("  A: 世界碰撞体 %d 个，空气墙 %d 个，浮空错位 %d 个，盒面悬空 %d 个（量了 %d 个盒子侧面；另有地下/顶上 %d、边界墙 %d、批量道具 %d、实心盒 %d、模型高出 %d）" % [
		n_a, n_bad_a, n_misaligned, n_fat, n_fat_checked, n_skip, n_bound, n_batch, n_solid, n_taller])
	print("  B: 采样点 %d 个，可疑 %d 个，聚成 %d 簇" % [n_b, n_bad_b, clusters.size()])
	var shown := 0
	for l in lines_fat:
		if shown >= MAX_LINES:
			break
		print(l)
		shown += 1
	shown = 0
	for l in lines_a:
		if shown >= MAX_LINES:
			print("    ... 其余 A 类结果省略 %d 条" % (lines_a.size() - MAX_LINES))
			break
		print(l)
		shown += 1
	shown = 0
	for l in lines_m:
		if shown >= MAX_LINES:
			break
		print(l)
		shown += 1
	shown = 0
	for l in lines_b:
		if shown >= MAX_LINES:
			print("    ... 其余 B 类结果省略 %d 条" % (lines_b.size() - MAX_LINES))
			break
		print(l)
		shown += 1

	_sum["a"] += n_a
	_sum["a_bad"] += n_bad_a
	_sum["b"] += n_b
	_sum["b_bad"] += n_bad_b
	_sum["clusters"] += clusters.size()
	_sum["mis"] += n_misaligned
	_sum["fat"] += n_fat
	_sum["bound"] += n_bound
	_table.append("%-7s 碰撞体 %-5d 空气墙 %-3d 浮空 %-3d 盒胖 %-3d 边界 %-2d | 采样 %-7d 可疑 %-4d 簇 %d" % [
		id, n_a, n_bad_a, n_misaligned, n_fat, n_bound, n_b, n_bad_b, clusters.size()])

func _cluster(bad: Dictionary) -> Array:
	var seen := {}
	var out: Array = []
	for key in bad.keys():
		if seen.has(key):
			continue
		var comp: Array = []
		var queue: Array = [key]
		seen[key] = true
		while not queue.is_empty():
			var cur: Vector3i = queue.pop_back()
			comp.append(cur)
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					for dz in range(-1, 2):
						var nk := cur + Vector3i(dx, dy, dz)
						if nk == cur or seen.has(nk) or not bad.has(nk):
							continue
						seen[nk] = true
						queue.append(nk)
		out.append({"pts": comp})
	out.sort_custom(func(a, b): return (a["pts"] as Array).size() > (b["pts"] as Array).size())
	return out

func _summary() -> void:
	print("")
	print("==== 汇总 ====")
	for l in _table:
		print("  " + str(l))
	print("  合计：碰撞体 %d 个，空气墙 %d 个，浮空错位 %d 个，盒面悬空 %d 个，边界墙 %d 个；采样 %d 点，可疑 %d 个，%d 簇" % [
		_sum["a"], _sum["a_bad"], _sum["mis"], _sum["fat"], _sum["bound"], _sum["b"], _sum["b_bad"], _sum["clusters"]])
