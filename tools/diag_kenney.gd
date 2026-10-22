extends SceneTree
## 验证：Kenney 的 glb 能不能**不经过编辑器导入**，用 GLTFDocument 在运行时加载。
##   godot --headless --path . --script res://tools/diag_kenney.gd
##
## 这是模型接入的成败关键：Godot 的 glb 导入器只在编辑器里注册，
## 若 GLTFDocument 能现场解析，则全部新下载的模型都能立即用上。

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var models = load("res://scripts/world/models.gd")

	print("== 1. GLTFDocument 直接解析测试 ==")
	var p := "res://assets/models/imported/kenney/char_character-a.glb"
	print("   原始文件存在: ", FileAccess.file_exists(p))
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(p, st)
	print("   append_from_file err=", err, " (0=OK)")
	if err == OK:
		var node = doc.generate_scene(st)
		print("   generate_scene -> ", (node.get_class() if node != null else "null"))
		if node != null:
			var meshes := 0
			var stack: Array = [node]
			while not stack.is_empty():
				var cur: Node = stack.pop_back()
				if cur is MeshInstance3D:
					meshes += 1
				for c in cur.get_children():
					stack.append(c)
			print("   网格数 = ", meshes)
			node.free()

	print("== 2. ModelsDB 回退链测试（未经导入的模型）==")
	var probes := ["char_character-a", "char_character-h", "prop_barrel", "prop_chest",
		"food_bread", "kit_wall_2x3",
		# 用户提供的模型（素材\ 里那批，大件已减面）
		"user_partygoer", "user_smiley", "user_office", "user_map", "user_neon",
		"user_player", "user_hotelhall", "user_car", "user_house94", "user_skinstealer",
		"user_crt", "user_parking", "user_recroom"]
	var bad := 0
	for nm in probes:
		var has_it: bool = models.has(str(nm))
		var r: Dictionary = models.spawn(str(nm))
		var nd = r.get("node")
		var meshes2 := 0
		if nd != null:
			var stack2: Array = [nd]
			while not stack2.is_empty():
				var cur2: Node = stack2.pop_back()
				if cur2 is MeshInstance3D:
					meshes2 += 1
				for c2 in cur2.get_children():
					stack2.append(c2)
		var ok: bool = has_it and nd != null and meshes2 > 0
		if not ok:
			bad += 1
		print("  %s %-20s has=%-5s 网格=%-3d 尺寸=%s" % [
			"OK  " if ok else "【失败】", nm, str(has_it), meshes2,
			str(r.get("size", Vector3.ZERO)).pad_decimals(2)])
		if nd != null:
			nd.free()

	print("== 结果：", "GLTFDocument 回退可用！" if bad == 0 else "%d 个失败" % bad, "==")
	quit(0 if bad == 0 else 1)
	return true
