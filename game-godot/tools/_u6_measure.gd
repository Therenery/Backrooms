extends SceneTree
## 临时探针：量 faceling 网格的包围盒与骨骼，用来定服装分带的高度。
##   godot --headless --path . --script res://tools/_u6_measure.gd

const ModelsDB := preload("res://scripts/world/models.gd")

var _frame := 0

func _process(_d: float) -> bool:
	_frame += 1
	if _frame > 1:
		quit()
		return true
	var r: Dictionary = ModelsDB.spawn("user_faceling")
	var n = r.get("node")
	if n == null:
		print("加载失败")
		return false
	var sk := _find_skel(n)
	if sk != null:
		print("骨骼数 ", sk.get_bone_count())
		for i in sk.get_bone_count():
			var p := sk.get_bone_global_rest(i).origin
			print("  %-14s rest=%s" % [sk.get_bone_name(i), p])
	for mi in _meshes(n):
		var m := mi as MeshInstance3D
		var mesh := m.mesh
		if mesh == null:
			continue
		print("网格 ", m.name, " aabb=", mesh.get_aabb())
		for i in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(i)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var lo := Vector3(1e9, 1e9, 1e9)
			var hi := -lo
			for v in vs:
				lo = lo.min(v)
				hi = hi.max(v)
			print("  surf%d n=%d lo=%s hi=%s idx=%s" % [i, vs.size(), lo, hi,
				(arr[Mesh.ARRAY_INDEX] != null)])
	n.free()
	return false

func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skel(c)
		if r != null:
			return r
	return null

func _meshes(n: Node) -> Array:
	var out := []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out
