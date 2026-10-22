extends SceneTree
## 验证 PropBatch 真的把多次摆放合并成了 MultiMesh：
## 看实例数、draw call、碰撞体数量是否符合预期。
## 用法：godot --headless --path . --script res://tools/diag_prop_batch.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var PropBatch := preload("res://scripts/world/prop_batch.gd")
	var root := Node3D.new()
	var pb = PropBatch.new()
	for i in range(6):
		pb.add("prop_desk_metal", Vector3(i * 2.5, 0, 0), 0.0, true)
	for i in range(6):
		pb.add("prop_office_chair", Vector3(i * 2.5, 0, 1.2), PI, false)
	for i in range(4):
		pb.add("prop_cabinet", Vector3(i * 1.4, 0, 3.0), 0.0, true)
	print("== PropBatch 自检 ==")
	print("  加入实例数: ", pb.count())
	pb.flush(root)
	var nodes := _count_nodes(root)
	var dc := _count_draw(root)
	print("  生成节点数: ", nodes)
	print("  估算 draw call: ", dc)
	for c in root.get_children():
		if c is MultiMeshInstance3D:
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			print("  %-34s 实例 %d  表面面数 %d" % [
				c.name, mm.instance_count, mm.mesh.get_surface_count()])
	root.free()
	quit(0)
	return true

func _count_nodes(n: Node) -> int:
	var c := 1
	for k in n.get_children():
		c += _count_nodes(k)
	return c

func _count_draw(n: Node) -> int:
	var d := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		d += (n as MeshInstance3D).mesh.get_surface_count()
	elif n is MultiMeshInstance3D:
		d += 1
	for k in n.get_children():
		d += _count_draw(k)
	return d
