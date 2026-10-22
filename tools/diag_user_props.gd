extends SceneTree
## 检查用户模型有没有真的被摆进各层。
##   godot --headless --path . --script res://tools/diag_user_props.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	var models = load("res://scripts/world/models.gd")
	print("== user_* 模型是否可用 ==")
	var names := ["user_player", "user_crt", "user_car", "user_office", "user_hotelhall",
		"user_parking", "user_house94", "user_map", "user_neon",
		"user_partygoer", "user_smiley", "user_skinstealer"]
	for n in names:
		var b: bool = models.has(str(n))
		var sz: Vector3 = models.get_aabb(str(n)).size
		print("  %s %-18s 尺寸=%s" % ["OK  " if b else "缺失", n, str(sz).pad_decimals(2)])

	# 逐层统计"视觉子树里挂了多少个模型实例"（按 ModelsDB 的 node 计数）
	print("== 各层模型实例数（含 user_*）==")
	var lids := ["L0", "L1", "L2", "L4", "L5", "L9", "L11", "L94", "L37"]
	for lid in lids:
		var def: Dictionary = lv_db.get_def(str(lid))
		if def.is_empty():
			print("  【没这层】", lid); continue
		var lv := Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 20240928)
		var total := 0
		var meshes := 0
		var stack: Array = [lv]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				meshes += 1
			# 模型容器：ModelsDB.spawn 返回的节点带 scale != 1 或名字带模型前缀
			if cur is Node3D and cur != lv:
				var nm := str(cur.name)
				if nm.begins_with("user_") or nm.begins_with("@SceneTree") or nm.begins_with("Node3D"):
					total += 1
			for c in cur.get_children():
				stack.append(c)
		print("  %-6s 网格=%-6d 疑似模型容器=%d" % [lid, meshes, total])
		lv.free()
	quit(0)
	return true
