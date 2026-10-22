extends SceneTree
## 检查用户放进 素材\ 的 glb：面数、尺寸、贴图大小、能不能加载。
##   godot --headless --path . --script res://tools/inspect_new_models.gd

const SRC := "user://"   # 占位；实际用绝对路径读

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	# 用户放模型的位置（工作区绝对路径）
	var dir := "F:/Projectsz/THE BACKROOMS/素材"
	var d := DirAccess.open(dir)
	if d == null:
		print("打不开目录: ", dir); quit(1); return true
	print("== 素材\\ 下的 glb ==")
	d.list_dir_begin()
	var names: Array = []
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and f.to_lower().ends_with(".glb"):
			names.append(f)
		f = d.get_next()
	d.list_dir_end()
	names.sort()
	for nm in names:
		var path := dir + "/" + str(nm)
		var size_mb: float = float(FileAccess.get_file_as_bytes(path).size()) / 1048576.0
		# 用 GLTFDocument 解析（同样绕开导入）
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		var err := doc.append_from_file(path, st)
		if err != OK:
			print("  【解析失败】", nm, " err=", err); continue
		var node = doc.generate_scene(st)
		if node == null:
			print("  【生成失败】", nm); continue
		var tris := 0
		var meshes := 0
		var texs := 0
		var stack: Array = [node]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				meshes += 1
				var mm: Mesh = (cur as MeshInstance3D).mesh
				if mm != null:
					tris += mm.get_faces().size() / 3
			for c in cur.get_children():
				stack.append(c)
		var aabb: AABB = _aabb(node)
		print("  %-48s %7.1fMB  网格=%-4d 三角面=%-8d 尺寸=%s" % [
			str(nm), size_mb, meshes, tris, str(aabb.size).pad_decimals(2)])
		node.free()
	quit(0)
	return true

func _aabb(root: Node) -> AABB:
	var res := AABB()
	var first := true
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is VisualInstance3D:
			var vi := cur as VisualInstance3D
			var b := vi.get_aabb()
			var xf := vi.transform
			for p in [b.position, b.position + b.size]:
				var w: Vector3 = xf * p
				if first:
					res = AABB(w, Vector3.ZERO); first = false
				else:
					res = res.expand(w)
		for c in cur.get_children():
			stack.append(c)
	return res
