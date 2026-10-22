extends SceneTree
## 统计每个道具模型的网格节点数与面片表面数，用来估算 draw call 预算。
## 用法：godot --headless --path . --script res://tools/diag_prop_mesh_cost.gd

var _done := false

const NAMES := [
	"prop_desk_metal", "prop_cabinet", "prop_office_chair", "prop_arm_chair",
	"prop_sofa", "prop_coffee_table", "prop_nightstand", "prop_bed",
	"prop_floor_lamp", "prop_shelf_steel", "prop_trash_can_metal", "prop_box_cardboard",
	"prop_traffic_cone", "prop_extinguisher_kr", "prop_toolbox_metal", "prop_barrel",
	"prop_tyre_old", "prop_suitcase", "prop_crate_wood", "prop_table_wood",
	"prop_chair_school", "prop_whiteboard", "prop_water_cooler", "prop_printer",
	"prop_sink", "prop_toilet", "prop_mirror", "prop_pallet", "prop_vent",
	"prop_coat_rack", "prop_hand_truck", "prop_hydrant", "prop_door_pp", "prop_airduct",
]

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ModelsDB := preload("res://scripts/world/models.gd")
	print("  %-22s %6s %6s %10s" % ["逻辑名", "网格数", "面数", "三角面"])
	for k in NAMES:
		var un := str(k)
		var r: Dictionary = ModelsDB.spawn(un)
		var n = r.get("node")
		if n == null:
			print("  %-22s 【缺失】" % un)
			continue
		var meshes := 0
		var surfaces := 0
		var tris := 0
		var stk: Array = [n]
		while not stk.is_empty():
			var cur: Node = stk.pop_back()
			if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
				meshes += 1
				var m: Mesh = (cur as MeshInstance3D).mesh
				surfaces += m.get_surface_count()
				for s in range(m.get_surface_count()):
					var arr: Array = m.surface_get_arrays(s)
					if arr.size() > 0 and arr[Mesh.ARRAY_INDEX] != null:
						tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
					elif arr.size() > 0 and arr[Mesh.ARRAY_VERTEX] != null:
						tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
			for c in cur.get_children():
				stk.append(c)
		print("  %-22s %6d %6d %10d" % [un, meshes, surfaces, tris])
		(n as Node3D).free()
	quit(0)
	return true
