extends RefCounted
## 模型批处理：把同一个模型的多次摆放合并成 MultiMesh。
##
## 为什么需要：下载来的写实家具一个模型动辄 5~9 个网格。一间办公室 30 张桌子
## 就是 270 个 draw call，119 个文件柜更是 600 个，直接顶爆性能红线。
## 同一个模型的所有摆放共用一份网格数据，MultiMesh 一个表面只花一次 draw call。
##
## 用法：
##   var pb := PropBatch.new()
##   pb.add("prop_desk_metal", pos, yaw, true)     # 最后一个参数是"要不要碰撞"
##   ...
##   pb.flush(self)                                 # 一次性挂到层级节点上
##
## 每个模型只实例化一次来读网格结构，之后全是 MultiMesh 实例变换。

const ModelsDB := preload("res://scripts/world/models.gd")

## 逻辑名 -> Array[Transform3D]
var _xf: Dictionary = {}
## 逻辑名 -> Array[Transform3D]，需要碰撞的那部分
var _solid: Dictionary = {}
## 已经提示过"拆不出单表面"的模型（避免刷屏）
static var _warned: Dictionary = {}

## 摆一个模型。yaw 是绕 Y 轴的角度（弧度），collide 决定要不要盒碰撞。
func add(name: String, pos: Vector3, yaw := 0.0, collide := false) -> bool:
	return add_xf(name, Transform3D(Basis(Vector3.UP, yaw), pos), collide)

## 直接给完整变换（需要倾斜/特殊朝向时用）
func add_xf(name: String, xf: Transform3D, collide := false) -> bool:
	if not ModelsDB.has(name):
		return false
	if not _xf.has(name):
		_xf[name] = []
		_solid[name] = []
	(_xf[name] as Array).append(xf)
	if collide:
		(_solid[name] as Array).append(xf)
	return true

func count() -> int:
	var n := 0
	for k in _xf.keys():
		n += (_xf[k] as Array).size()
	return n

func is_empty() -> bool:
	return _xf.is_empty()

## 生成 MultiMesh 并挂到 parent 下。挂完清空，可以继续往里加。
func flush(parent: Node3D) -> void:
	for k in _xf.keys():
		var name := str(k)
		_flush_one(parent, name, _xf[k], _solid[k])
	_xf.clear()
	_solid.clear()

func _flush_one(parent: Node3D, name: String, xfs: Array, solids: Array) -> void:
	if xfs.is_empty():
		return
	var info: Dictionary = ModelsDB.spawn(name)
	if info["node"] == null:
		return
	var proto: Node3D = info["node"]
	var box: AABB = info["aabb"]
	# 归位偏移：把 AABB 的脚底挪到 y=0、水平中心挪到 x/z=0
	var off := -Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var ground := Transform3D(Basis(), off)
	# 收集网格节点及其在模型里的相对变换
	var meshes: Array = []
	_collect(proto, proto.transform, meshes)
	for item in meshes:
		var mi: MeshInstance3D = item[0]
		var rel: Transform3D = item[1]
		var m: Mesh = mi.mesh
		if m == null:
			continue
		# 单表面网格直接交给 MultiMesh（不用重建，省一份内存，也避开个别网格
		# 数组重建失败的问题）。多表面才拆，拆不出来就整块退回逐实例画，
		# 免得同一块网格画两遍。
		var n_surf := m.get_surface_count()
		if n_surf == 1:
			_add_multimesh(parent, name, 0, m, rel, ground, xfs)
			continue
		var singles: Array = []
		var ok := true
		for s in range(n_surf):
			var single := _single_surface(m, s)
			if single == null:
				ok = false
				break
			singles.append(single)
		if not ok:
			if not _warned.has(name):
				_warned[name] = true
				print("[PropBatch] %s 的网格无法拆成单表面，退回逐实例 MeshInstance3D" % name)
			for xf in xfs:
				var inst := MeshInstance3D.new()
				inst.mesh = m
				inst.transform = (xf as Transform3D) * ground * rel
				parent.add_child(inst)
			continue
		for s in range(singles.size()):
			_add_multimesh(parent, name, s, singles[s], rel, ground, xfs)
	proto.free()
	# 碰撞：每个实例一个盒（静态，不占 draw call）
	if solids.is_empty():
		return
	var h := box.size.y
	for xf in solids:
		var body := StaticBody3D.new()
		body.collision_layer = Geom.LAYER_WORLD
		body.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
		body.transform = xf as Transform3D
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(maxf(box.size.x - 0.04, 0.05), maxf(h - 0.02, 0.05),
			maxf(box.size.z - 0.04, 0.05))
		cs.shape = sh
		cs.position = Vector3(0, h * 0.5, 0)
		body.add_child(cs)
		parent.add_child(body)

## 把一个网格（单表面）铺成 MultiMesh，每个摆放位置一个实例。
func _add_multimesh(parent: Node3D, name: String, idx: int, mesh: Mesh,
		rel: Transform3D, ground: Transform3D, xfs: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in range(xfs.size()):
		mm.set_instance_transform(i, (xfs[i] as Transform3D) * ground * rel)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "batch_%s_%d" % [name, idx]
	mmi.multimesh = mm
	parent.add_child(mmi)

## 递归收集网格节点。xf 是"模型空间 -> 缩放后空间"的累积变换。
func _collect(n: Node, xf: Transform3D, out: Array) -> void:
	if n is MeshInstance3D:
		out.append([n, xf])
	for c in n.get_children():
		var child_xf := xf
		if c is Node3D:
			child_xf = xf * (c as Node3D).transform
		_collect(c, child_xf, out)

## 把多表面网格拆出单个表面，MultiMesh 一个表面一个实例。
## 拆不出来（数组为空）时返回 null，那个表面就不画了。
func _single_surface(m: Mesh, s: int) -> ArrayMesh:
	var arrays := m.surface_get_arrays(s)
	if arrays.is_empty():
		return null
	if arrays[Mesh.ARRAY_VERTEX] == null:
		return null
	if (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		return null
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(m.surface_get_primitive_type(s), arrays)
	# 有些网格的数组重建失败（索引越界之类），这时会得到 0 个表面
	if am.get_surface_count() == 0:
		return null
	am.surface_set_material(0, m.surface_get_material(s))
	return am
