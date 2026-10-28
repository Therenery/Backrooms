extends SceneTree
## 量 polyhaven 新模型的真实尺寸/面数，用来定 SCALE_FIX。
##   godot --headless --path . --script res://tools/probe_polyhaven.gd

const DIR := "res://assets/models/imported/polyhaven"

func _process(_delta: float) -> bool:
	var d := DirAccess.open(DIR)
	if d == null:
		print("打不开 ", DIR); quit(1); return true
	var dirs: Array = []
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if d.current_is_dir() and not f.begins_with("."):
			dirs.append(f)
		f = d.get_next()
	d.list_dir_end()
	dirs.sort()
	print("== polyhaven 模型实测 ==")
	for sub in dirs:
		var gltf := ""
		var sd := DirAccess.open(DIR + "/" + str(sub))
		if sd == null:
			continue
		sd.list_dir_begin()
		var g := sd.get_next()
		while g != "":
			if not sd.current_is_dir() and g.to_lower().ends_with(".gltf"):
				gltf = g
			g = sd.get_next()
		sd.list_dir_end()
		if gltf == "":
			print("  【无 gltf】", sub); continue
		var path: String = DIR + "/" + str(sub) + "/" + gltf
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		var err := doc.append_from_file(path, st)
		if err != OK:
			print("  【解析失败】", sub, " err=", err); continue
		var node = doc.generate_scene(st)
		if node == null:
			print("  【生成失败】", sub); continue
		var tris := 0
		var meshes := 0
		var mats := {}
		var stack: Array = [node]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				meshes += 1
				var mi := cur as MeshInstance3D
				if mi.mesh != null:
					tris += mi.mesh.get_faces().size() / 3
				if mi.get_surface_override_material_count() > 0:
					for i in mi.get_surface_override_material_count():
						var m = mi.get_surface_override_material(i)
						if m != null:
							mats[m.resource_name] = true
				elif mi.mesh != null:
					for i in mi.mesh.get_surface_count():
						var m2 = mi.mesh.surface_get_material(i)
						if m2 != null:
							mats[m2.resource_name] = true
			for c in cur.get_children():
				stack.append(c)
		var aabb: AABB = _aabb(node)
		print("  %-22s 网格=%-3d 面=%-7d 尺寸=%.3f x %.3f x %.3f  底=%.3f  材质=%d" % [
			str(sub), meshes, tris, aabb.size.x, aabb.size.y, aabb.size.z, aabb.position.y, mats.size()])
		node.free()
	print("== 完 ==")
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
			var xf := vi.global_transform if vi.is_inside_tree() else vi.transform
			for p in [b.position, b.position + b.size]:
				var wp: Vector3 = xf * p
				if first:
					res = AABB(wp, Vector3.ZERO); first = false
				else:
					res = res.expand(wp)
		for c in cur.get_children():
			stack.append(c)
	return res
