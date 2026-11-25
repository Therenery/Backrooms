extends SceneTree
## 临时探针：打印 user_faceling 的节点树、网格表面、材质与顶点色使用情况。
##   godot --headless --path . --script res://tools/_u6_inspect.gd

const ModelsDB := preload("res://scripts/world/models.gd")

var _frame := 0

func _process(_d: float) -> bool:
	_frame += 1
	if _frame > 1:
		quit()
		return true
	for id in ["user_faceling", "user_wretch"]:
		var r: Dictionary = ModelsDB.spawn(id)
		var n = r.get("node")
		if n == null:
			print(id, " 加载失败")
			continue
		print("==== ", id, " ====")
		_dump(n, 0)
		n.free()
	return false

func _dump(n: Node, depth: int) -> void:
	var pad := "  ".repeat(depth)
	var extra := ""
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var m := mi.mesh
		if m != null:
			extra = " surfaces=%d" % m.get_surface_count()
			for i in m.get_surface_count():
				var arr := m.surface_get_arrays(i)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var cols = arr[Mesh.ARRAY_COLOR]
				var bones = arr[Mesh.ARRAY_BONES]
				extra += "\n%s  surf%d verts=%d color=%s bones=%s" % [
					pad, i, verts.size(),
					("有(%d)" % (cols as PackedColorArray).size()) if cols != null else "无",
					("有" if bones != null else "无")]
				var mat := m.surface_get_material(i)
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					extra += " albedo=%s vcolor=%s tex=%s" % [
						sm.albedo_color, sm.vertex_color_use_as_albedo,
						sm.albedo_texture.resource_path if sm.albedo_texture != null else "无"]
				elif mat != null:
					extra += " mat=%s" % mat.get_class()
	print("%s%s (%s)%s" % [pad, n.name, n.get_class(), extra])
	for c in n.get_children():
		_dump(c, depth + 1)
