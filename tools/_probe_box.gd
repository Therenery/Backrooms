extends SceneTree
## 临时探针：遍历全部物品 id，检查手持外观（ItemVisual.make_body）是不是纯方块。
## 用法：godot --headless --path . --script res://tools/_probe_box.gd

var IV

func _mesh_kinds(root_node: Node) -> Dictionary:
	var boxes := 0
	var others := 0
	var total := 0
	var stack: Array = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			total += 1
			if mi.mesh is BoxMesh:
				boxes += 1
			else:
				others += 1
		for c in n.get_children():
			stack.append(c)
	return {"boxes": boxes, "others": others, "total": total}

func _process(_d: float) -> bool:
	var items = root.get_node_or_null("Items")
	if items == null:
		print("NO_AUTOLOAD_Items")
		quit(1)
		return true
	IV = load("res://scripts/world/item_visual.gd")
	var ids: Array = items.all_ids()
	ids.sort()
	var boxy: Array = []
	var ok: Array = []
	for raw in ids:
		var id := str(raw)
		var def: Dictionary = items.get_def(id)
		var shape := str(def.get("shape", "box"))
		var body: Node3D = IV.make_body(id, true)
		if body == null:
			print("NULL id=%s shape=%s" % [id, shape])
			continue
		var real := body.has_meta("real_model")
		var k := _mesh_kinds(body)
		var ab: AABB = body.get_meta("aabb", IV.mesh_for(id).get_aabb())
		var all_box: bool = (not real) and int(k["others"]) == 0 and int(k["total"]) > 0
		var line := "%s id=%s shape=%s meshes=%d all_box=%s real=%s aabb=%.3f,%.3f,%.3f" % [
			"BOX " if all_box else "ok  ", id, shape, int(k["total"]),
			str(all_box), str(real), ab.size.x, ab.size.y, ab.size.z,
		]
		if all_box:
			boxy.append(line)
		else:
			ok.append(line)
	print("---- ALL_BOX (%d) ----" % boxy.size())
	for l in boxy:
		print(l)
	print("---- NOT_BOX (%d) ----" % ok.size())
	for l in ok:
		print(l)
	quit(0)
	return true
