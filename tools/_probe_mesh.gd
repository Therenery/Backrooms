extends SceneTree
## 临时探针：遍历全部物品，找出外观还是默认方块（0.20×0.14×0.20）的。

var t := 0.0
var done := false
var IV

func _initialize() -> void:
	IV = load("res://scripts/world/item_visual.gd")
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _process(d: float) -> bool:
	t += d
	if done or t < 1.5:
		return false
	done = true
	var box_size := Vector3(0.20, 0.14, 0.20)
	var bad := []
	var ids: Array = root.get_node("Items").all_ids()
	for id in ids:
		var m: Mesh = IV.mesh_for(str(id))
		if m is BoxMesh and (m as BoxMesh).size.is_equal_approx(box_size):
			bad.append(str(id))
	print("BOXMESH n=%d  %s" % [bad.size(), str(bad)])
	return true
