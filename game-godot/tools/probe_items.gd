extends SceneTree
## 新物品自检：条目在不在、网格是不是真的换成了专用形状（不是悄悄退回方块）。
## 注意：--script 模式下自动加载项的名字在编译期不可用，一律运行时取。
var _go := false

func _process(_d: float) -> bool:
	if _go:
		return false
	_go = true
	var items = root.get_node_or_null("Items")
	if items == null:
		print("NO_ITEMS")
		quit(1)
		return true
	var vis = load("res://scripts/world/item_visual.gd")
	var ids := ["thermos", "thermos_almond", "spray_red", "spray_blue", "paint_can", "knife"]
	for id in ids:
		var d: Dictionary = items.get_def(id)
		if d.is_empty():
			print("MISS ", id)
			continue
		var m: Mesh = vis.mesh_for(id)
		var b: AABB = m.get_aabb()
		print("%s ok shape=%s kind=%s box=%.3f,%.3f,%.3f" % [
			id, str(d.get("shape", "")), str(d.get("kind", "")), b.size.x, b.size.y, b.size.z])
	print("fill=", items.get_def("thermos").get("use_tool", {}).get("fill", false),
		" returns=", items.get_def("thermos_almond").get("returns", ""),
		" wallmarks=", items.get_def("spray_red").get("use_tool", {}).get("wallmarks", ""))
	quit()
	return true
