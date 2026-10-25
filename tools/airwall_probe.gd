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
##   B. 在玩家可行走高度 y = 0.2 / 0.9 / 1.7 上按 0.5m 网格取点，做形状查询。
##      被挡住、且周围 0.6m 内没有可见网格（地板/天花板这类大平板不算）的点，
##      按相邻关系聚成簇，报簇中心、范围和遮挡体。
##
## 只看玩家真正会撞到的东西：查询掩码用 LAYER_WORLD（玩家的 collision_mask 就是它）。
##
## 无限层只查原点那一块：拼贴副本是同一份几何平移出来的，
## 原点块没问题，副本就不会有问题（诊断时把 tile_r 设成 0，省掉重复生成）。

const LAYER_WORLD := 1
const TOL := 0.25          # 网格覆盖容差（米）
const NEAR := 0.6          # 采样点周围多远算"有东西看得见"
const STEP := 0.5          # 采样网格间距
const HEIGHTS := [0.2, 0.9, 1.7]
const BUCKET := 8.0        # 网格 AABB 的粗分桶边长
const MAX_LINES := 40      # 每层最多打印多少条

var _ids: Array = []
var _only := PackedStringArray()
var _i := 0
var _state := 0
var _wait := 0
var _lv: Node3D = null
var _t0 := 0
var _sum := {"a": 0, "a_bad": 0, "b": 0, "b_bad": 0, "clusters": 0}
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
	for id in db.all_ids(true, true):
		if _only.is_empty() or _only.has(str(id)):
			_ids.append(str(id))
	print("==== 空气墙诊断 ====")
	print("待查层级 %d 个：%s" % [_ids.size(), ", ".join(_ids)])
	print("判据：A=碰撞体无网格覆盖(容差%.2fm)  B=可行走点被挡且%.1fm内无竖直网格" % [TOL, NEAR])
	return true

func _spawn_level(id: String) -> void:
	var db = root.get_node_or_null("Levels")
	var def: Dictionary = db.get_def(id).duplicate(true)
	# 拼贴副本不参与诊断，省掉几十次重复生成
	def["tile_r"] = 0
	_t0 = Time.get_ticks_msec()
	_lv = Node3D.new()
	_lv.set_script(load("res://scripts/world/level.gd"))
	# 必须先 setup 再进树：进树就会触发 _ready，_ready 里要读 def 决定
	# 要不要拼贴、撒补给。顺序反了就是拿空 def 生成一遍，跟游戏里不是同一个场景。
	_lv.setup(def, 20240928)
	print("  [spawn] setup 完成，进树")
	root.add_child(_lv)
	print("  [spawn] 进树完成")

# ---------------------------------------------------------------- 收集
func _collect() -> Dictionary:
	var meshes: Array = []     # AABB
	var vert: Array = []       # 该网格算不算"竖直遮挡物"
	var buckets: Dictionary = {}
	_walk(_lv, Transform3D(), meshes, vert, buckets)
	return {"m": meshes, "v": vert, "b": buckets}

func _walk(n: Node, _xf: Transform3D, meshes: Array, vert: Array, buckets: Dictionary) -> void:
	if n != _lv and str(n.name).begins_with("Tile_"):
		return
	if n is MultiMeshInstance3D:
		var mmi := n as MultiMeshInstance3D
		if mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.is_visible_in_tree():
			var m: Mesh = mmi.multimesh.mesh
			var la := m.get_aabb()
			for k in range(mmi.multimesh.instance_count):
				var xf: Transform3D = mmi.global_transform * mmi.multimesh.get_instance_transform(k)
				_add_mesh(xf * la, meshes, vert, buckets)
	elif n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null and mi.is_visible_in_tree():
			_add_mesh(mi.global_transform * mi.get_aabb(), meshes, vert, buckets)
	for c in n.get_children():
		_walk(c, _xf, meshes, vert, buckets)

func _add_mesh(a: AABB, meshes: Array, vert: Array, buckets: Dictionary) -> void:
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
	var mn := Vector3i(floori(a.position.x / BUCKET), floori(a.position.y / BUCKET), floori(a.position.z / BUCKET))
	var mx := Vector3i(floori(a.end.x / BUCKET), floori(a.end.y / BUCKET), floori(a.end.z / BUCKET))
	for x in range(mn.x, mx.x + 1):
		for y in range(mn.y, mx.y + 1):
			for z in range(mn.z, mx.z + 1):
				var key := Vector3i(x, y, z)
				if not buckets.has(key):
					buckets[key] = []
				(buckets[key] as Array).append(idx)

func _finite(a: AABB) -> bool:
	var v := a.position
	var s := a.size
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z) 		and is_finite(s.x) and is_finite(s.y) and is_finite(s.z)

func _cand(a: AABB, data: Dictionary) -> Array:
	if not _finite(a):
		return []
	var buckets: Dictionary = data["b"]
	var out := {}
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

## 这个 AABB 有没有被某个可见网格盖住
func _covered(a: AABB, data: Dictionary) -> bool:
	if a.size.x <= 0.0 or a.size.y <= 0.0 or a.size.z <= 0.0:
		return true
	var vol := a.get_volume()
	for idx in _cand(a, data):
		var m: AABB = data["m"][idx]
		if m.grow(TOL).encloses(a):
			return true
		var it := m.intersection(a)
		if it.size.x * it.size.y * it.size.z >= vol * 0.85:
			return true
	return false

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
	return best

# ---------------------------------------------------------------- 碰撞体 AABB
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
		var r2: float = maxf(s.top_radius, s.bottom_radius)
		local = AABB(Vector3(-r2, -h2, -r2), Vector3(r2 * 2.0, s.height, r2 * 2.0))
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
	var cover_cache := {}

	# ---- A. 碰撞体逐个查覆盖
	var stack: Array = [_lv]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionShape3D and (n as CollisionShape3D).shape != null:
			var body := n.get_parent()
			while body != null and not (body is CollisionObject3D):
				body = body.get_parent()
			if body != null and int((body as CollisionObject3D).collision_layer) & LAYER_WORLD != 0:
				n_a += 1
				var a := _shape_aabb(n)
				if not _covered(a, data):
					n_bad_a += 1
					lines_a.append("    [A] %s  %s  形状=%s" % [
						_desc(body), _fmt_aabb(a), n.shape.get_class()])
		for c in n.get_children():
			stack.append(c)

	# ---- B. 可行走高度点查询
	var tw: float = float(_lv.W) * float(_lv.cell)
	var th: float = float(_lv.H) * float(_lv.cell)
	print("  [probe] A 完成，开始 B：%.1f x %.1f m" % [tw, th])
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
	var nx := int(floor(tw / STEP))
	var nz := int(floor(th / STEP))
	for gx in range(nx):
		var x := (float(gx) + 0.5) * STEP
		for gz in range(nz):
			var z := (float(gz) + 0.5) * STEP
			for hi in range(HEIGHTS.size()):
				var p := Vector3(x, float(HEIGHTS[hi]), z)
				n_b += 1
				params.transform = Transform3D(Basis(), p)
				var hits := space.intersect_shape(params, 4)
				if hits.is_empty():
					continue
				var near := _near_vert(p, data)
				var blocker_desc := ""
				var uncovered := false
				for h in hits:
					var col = h.get("collider")
					if col == null or not is_instance_valid(col):
						continue
					var key2: int = col.get_instance_id()
					if not cover_cache.has(key2):
						var ba := _body_aabb(col)
						cover_cache[key2] = {"ok": _covered(ba, data), "d": _desc(col), "a": ba}
					var ci: Dictionary = cover_cache[key2]
					if blocker_desc == "":
						blocker_desc = "%s %s" % [ci["d"], _fmt_aabb(ci["a"])]
					if not bool(ci["ok"]):
						uncovered = true
				if near > NEAR or uncovered:
					var gk := Vector3i(gx, hi, gz)
					bad[gk] = true
					if not info.has(gk):
						info[gk] = ("遮挡体无网格覆盖；" if uncovered else "") + "最近竖直网格 %.2fm；%s" % [near, blocker_desc]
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
	print("---- %s (%s)  %.1fs" % [id, str(_lv.def.get("builder", "?")), float(ms) / 1000.0])
	print("  A: 世界碰撞体 %d 个，无网格覆盖 %d 个" % [n_a, n_bad_a])
	print("  B: 采样点 %d 个，可疑 %d 个，聚成 %d 簇" % [n_b, n_bad_b, clusters.size()])
	var shown := 0
	for l in lines_a:
		if shown >= MAX_LINES:
			print("    ... 其余 A 类结果省略 %d 条" % (lines_a.size() - MAX_LINES))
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
	_table.append("%-7s A %5d/%-4d  B %6d/%-4d  簇 %d" % [id, n_bad_a, n_a, n_bad_b, n_b, clusters.size()])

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
	print("  合计：A 碰撞体 %d 个，无网格覆盖 %d 个；B 采样点 %d 个，可疑 %d 个，%d 簇" % [
		_sum["a"], _sum["a_bad"], _sum["b"], _sum["b_bad"], _sum["clusters"]])
