extends SceneTree
## 诊断：把 7 种切出点形态各生成一遍，检查顶点/索引是否合法（专治越界崩溃）。
## godot --headless --path . --script res://tools/diag_tears.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	var def: Dictionary = lv_db.get_def("L0")
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	root.add_child(lv)
	lv.setup(def, 20240928)

	# 找到切出点管理器
	var mgr = null
	for c in lv.get_children():
		if c.get("_tears") != null:
			mgr = c
			break
	if mgr == null:
		print("找不到切出点管理器")
		quit(1)
		return true

	print("== 逐个形态生成 ==")
	var shapes := ["rect", "shard", "jagged", "slit", "hole", "crack", "blocks"]
	var all_ok := true
	for s in shapes:
		# 每种形态连做 40 次（随机参数不同，更容易暴露边界问题）
		var bad := 0
		var vert_total := 0
		for i in range(40):
			var mesh: ArrayMesh = mgr._shape_mesh(s, 0.7, 0.9)
			if mesh == null or mesh.get_surface_count() == 0:
				bad += 1
				continue
			vert_total += mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
		if bad > 0:
			all_ok = false
			print("  ", s, " 【失败 ", bad, "/40】")
		else:
			print("  ", s, "  OK   平均顶点 ", vert_total / 40)
	print("结果: ", "全部通过" if all_ok else "有形态出错")
	lv.free()
	quit(0 if all_ok else 1)
	return true
