extends SceneTree
## 诊断：确认外部模型真的摆进了层级，并统计数量。
## godot --headless --path . --script res://tools/diag_models.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var models = load("res://scripts/world/models.gd")
	print("== 模型库可用条目 ==")
	var av: Array = models.available()
	print("   可用 ", av.size(), " 个: ", av)
	print("   缺失（会回退程序化）: ", ["crate", "car", "locker", "vending"])
	# 全量尺寸体检：找出明显不合理的尺寸（>2.6 米或 <5 厘米的物件）
	print("== 全量尺寸体检（偏大 >2.6m / 偏小 <0.05m）==")
	var suspicious: Array = []
	for name2 in av:
		var b2: AABB = models.get_aabb(str(name2))
		var s2 := b2.size
		var mx: float = maxf(s2.x, maxf(s2.y, s2.z))
		if mx > 2.6:
			suspicious.append("  【偏大】%-16s %s" % [str(name2), s2])
		elif mx < 0.05:
			suspicious.append("  【偏小】%-16s %s" % [str(name2), s2])
	if suspicious.is_empty():
		print("  没有明显异常")
	else:
		for s3 in suspicious:
			print(s3)
	for name in ["desk", "chair", "shelf", "trashcan", "box", "wet_floor_sign", "plant", "shutter", "airduct",
			"car_sedan", "car_suv", "car_van", "car_truck", "traffic_cone"]:
		var box: AABB = models.get_aabb(name)
		print("   ", name, " 尺寸=", box.size, " 中心=", box.get_center())

	var lv_db = root.get_node_or_null("Levels")
	for lid in ["L0", "L4", "L11"]:
		var def: Dictionary = lv_db.get_def(lid)
		var lv := Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 20240928)
		# 统计：有多少子节点挂着 MeshInstance3D（外部模型实例）
		var holders := 0
		var meshes := 0
		for c in lv.get_children():
			var has_mesh := false
			for cc in c.get_children():
				if cc is MeshInstance3D or (cc is Node3D and cc.get_child_count() > 0 and cc.get_child(0) is MeshInstance3D):
					has_mesh = true
			if has_mesh:
				holders += 1
			for cc in c.get_children():
				if cc is MeshInstance3D:
					meshes += 1
		print("[", lid, "] 层级子节点 ", lv.get_child_count(), "，含网格的子节点 ", holders,
			"，直接 MeshInstance ", meshes, "，可走点 ", lv.walk_pts.size())
		lv.free()
	quit(0)
	return true
