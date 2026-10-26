extends SceneTree
## 全量模型自检：把 CATALOG 里每个逻辑名都实例化一次，打印实测 AABB、面数、缩放系数。
##
## 用法：godot --headless --path . --script res://tools/audit_models.gd
##
## 输出分三段：
##   ① 每个模型的原始实测尺寸（未乘 SCALE_FIX）与三角面数；
##   ② 汇总：缺失的、超过 5 万面的；
##   ③ 按 SCALE_FIX 缩放后的最终尺寸。
##
## 这份输出就是 SCALE_FIX 里那些系数的来源，改系数前先跑一遍。

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ModelsDB := preload("res://scripts/world/models.gd")
	var names: Array = ModelsDB.CATALOG.keys()
	names.sort()

	print("=== ① 逐个实测（尺寸为模型原始单位，未乘缩放系数）===")
	print("%-26s %9s %9s %9s %8s %5s" % ["逻辑名", "X(m)", "Y(m)", "Z(m)", "三角面", "网格"])
	var bad: Array = []
	var heavy: Array = []
	var rows: Array = []
	for k in names:
		var un := str(k)
		var n: Node3D = null
		var ps = ModelsDB.get_scene(un)
		if ps != null:
			n = ps.instantiate()
		else:
			n = ModelsDB._instantiate_gltf(un)
		if n == null:
			bad.append(un)
			print("%-26s 【实例化失败】" % un)
			continue
		var box: AABB = ModelsDB._calc_aabb(n)
		var sc := ModelsDB.get_scale(un)
		var tris := _count_tris(n)
		if tris > 50000:
			heavy.append([un, tris])
		print("%-26s %9.3f %9.3f %9.3f %8d %5d" % [un, box.size.x, box.size.y, box.size.z, tris, _count_meshes(n)])
		rows.append([un, box.size, sc, tris])
		n.free()

	print("\n=== ② 汇总 ===")
	print("CATALOG 条目 %d，实例化成功 %d，失败 %d" % [names.size(), rows.size(), bad.size()])
	if not bad.is_empty():
		print("失败清单：")
		for b in bad:
			print("  " + str(b))
	if heavy.is_empty():
		print("没有超过 5 万面的模型。")
	else:
		print("超过 5 万面（需要说明取舍）：")
		for h in heavy:
			print("  %-24s %8d 面" % [h[0], h[1]])

	print("\n=== ③ 按 SCALE_FIX 缩放后的最终尺寸（米）===")
	print("%-26s %7s %8s %8s %8s" % ["逻辑名", "系数", "X", "Y", "Z"])
	for row in rows:
		var sc := float(row[2])
		if is_equal_approx(sc, 1.0):
			continue
		var s: Vector3 = row[1]
		print("%-26s %7.4f %8.3f %8.3f %8.3f" % [row[0], sc, s.x * sc, s.y * sc, s.z * sc])
	quit(0)
	return true

func _count_tris(root: Node) -> int:
	var tris := 0
	var stk: Array = [root]
	while not stk.is_empty():
		var cur: Node = stk.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			var m: Mesh = (cur as MeshInstance3D).mesh
			for s in range(m.get_surface_count()):
				var arr: Array = m.surface_get_arrays(s)
				if arr.size() > 0 and arr[Mesh.ARRAY_INDEX] != null:
					tris += int((arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3.0)
				elif arr.size() > 0 and arr[Mesh.ARRAY_VERTEX] != null:
					tris += int((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3.0)
		for c in cur.get_children():
			stk.append(c)
	return tris

func _count_meshes(root: Node) -> int:
	var n := 0
	var stk: Array = [root]
	while not stk.is_empty():
		var cur: Node = stk.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			n += 1
		for c in cur.get_children():
			stk.append(c)
	return n
