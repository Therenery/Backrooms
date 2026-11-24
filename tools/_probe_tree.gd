extends SceneTree
## 临时探针：dump 指定模型节点树 + 每个网格在根空间的 AABB。

var MDB

func _initialize() -> void:
	MDB = load("res://scripts/world/models.gd")
	for name in ["prop_suitcase", "blend_notebook", "laptop", "toolbox", "extinguisher", "knife", "axe", "blend_lighter", "wall_clock2"]:
		var info: Dictionary = MDB.spawn(name)
		var n: Node3D = info.get("node", null)
		if n == null:
			print("MISS ", name)
			continue
		print("=== %s  aabb=%s size=%s" % [name, str(info.get("aabb")), str(info["aabb"].size)])
		_dump(n, "  ", n)
		n.queue_free()
	quit()

func _rel(n: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf

func _dump(n: Node, ind: String, root: Node3D) -> void:
	for c in n.get_children():
		var extra := ""
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if mi.mesh != null:
				var xf := _rel(mi, root)
				var a: AABB = xf * mi.mesh.get_aabb()
				extra = " size=(%.3f,%.3f,%.3f) ctr=(%.3f,%.3f,%.3f) surf=%d" % [
					a.size.x, a.size.y, a.size.z, a.get_center().x, a.get_center().y, a.get_center().z, mi.mesh.get_surface_count()]
		print("%s%s (%s)%s" % [ind, c.name, c.get_class(), extra])
		_dump(c, ind + "  ", root)
