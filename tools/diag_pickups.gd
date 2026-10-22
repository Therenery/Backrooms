extends SceneTree
## 诊断：掉落物是否用**预制场景**实例化？外观是否按物品数据配对？
## godot --headless --path . --script res://tools/diag_pickups.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var PickupsDB = load("res://scripts/world/pickups.gd")
	print("== 掉落物自检 ==")
	# 挑几个不同形状的物品，验证 shape → 网格 的映射
	var probes := ["almond", "water_bottle", "bandage", "presses", "phone", "chalk", "lighter"]
	var holder := Node3D.new()
	root.add_child(holder)
	var bad := 0
	for id in probes:
		var items = root.get_node_or_null("Items")
		var def: Dictionary = items.get_def(str(id))
		if def.is_empty():
			print("  【没有这个物品】", id)
			bad += 1
			continue
		PickupsDB.spawn(holder, str(id), 2, Vector3.ZERO)
		# 找刚生成的那个
		var p: Node = null
		for c in holder.get_children():
			if str(c.get("item_id")) == str(id):
				p = c
				break
		if p == null:
			print("  【没生成】", id)
			bad += 1
			continue
		var src: String = str(p.scene_file_path)
		var from_scene: bool = src == "res://scenes/pickups/pickup.tscn"
		var spin = p.get("spin")
		var mesh_kind := "无"
		if spin != null and is_instance_valid(spin):
			for c2 in (spin as Node).get_children():
				if c2 is MeshInstance3D:
					var mm: Mesh = (c2 as MeshInstance3D).mesh
					mesh_kind = mm.get_class() if mm != null else "null"
					if mm is BoxMesh:
						mesh_kind = "Box"
					elif mm is CylinderMesh:
						mesh_kind = "Cylinder"
		var shape := str(def.get("shape", "box"))
		var want := "Cylinder" if shape in ["bottle", "can", "coin"] else "Box"
		var ok := from_scene and mesh_kind == want
		if not ok:
			bad += 1
		print("  %s %-13s 形状=%-8s 网格=%-9s 来自场景=%s" % [
			"OK  " if ok else "【错】", id, shape, mesh_kind, str(from_scene)])
		p.free()
	holder.free()
	print("== 结果：", "全部正确" if bad == 0 else "%d 项有问题" % bad, "==")
	quit(0 if bad == 0 else 1)
	return true
