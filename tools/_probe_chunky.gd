extends SceneTree
## 临时探针：扫描全部物品的手持网格，找出"看起来是方块"的件。
##
## 判定：包围盒三个维度都超过 9 厘米、且最长边 / 最短边 < 2.1
## → 拿在手里就是一个方墩，看不出是什么东西。

var t := 0.0
var done := false

func _initialize() -> void:
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _process(d: float) -> bool:
	t += d
	if done or t < 1.5:
		return false
	done = true
	var iv = load("res://scripts/world/item_visual.gd")
	var items := root.get_node("Items")
	var ids: Array = items.all_ids()
	ids.sort()
	print("SCAN n=%d" % ids.size())
	var sus: Array = []
	var boxmesh: Array = []
	for id in ids:
		var mesh: Mesh = iv.mesh_for(str(id))
		var shape := str(items.get_def(str(id)).get("shape", "box"))
		if mesh is BoxMesh:
			boxmesh.append(str(id))
		var s: Vector3 = mesh.get_aabb().size
		var mx: float = maxf(s.x, maxf(s.y, s.z))
		var mn: float = minf(s.x, minf(s.y, s.z))
		var ratio: float = mx / maxf(mn, 0.0001)
		var chunk := mx > 0.09 and mn > 0.09 and ratio < 2.1
		print("ITEM %-20s shape=%-7s cls=%-12s size=(%.3f, %.3f, %.3f) ratio=%.2f%s" % [
			str(id), shape, mesh.get_class(), s.x, s.y, s.z, ratio,
			("  <== CHUNKY" if chunk else "")])
		if chunk:
			sus.append(str(id))
	print("BOX_FALLBACK n=%d %s" % [boxmesh.size(), str(boxmesh)])
	print("CHUNKY n=%d %s" % [sus.size(), str(sus)])
	return true
