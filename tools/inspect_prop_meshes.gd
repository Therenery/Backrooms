extends SceneTree
## 一次性排查脚本：把可疑模型的节点树和每个网格的包围盒打出来，
## 看它是不是"一个文件里塞了好几件东西"（那样按整体高度缩放就会失真）。
## 用法：godot --headless --path . --script res://tools/inspect_prop_meshes.gd

var _done := false

const NAMES := [
	"prop_printer", "prop_toilet", "prop_trash_can_metal", "prop_suitcase",
	"prop_water_cooler", "prop_door_pp", "prop_office_chair", "prop_sink",
	"prop_vent", "prop_coat_rack", "prop_whiteboard",
]

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ModelsDB := preload("res://scripts/world/models.gd")
	for un in NAMES:
		var r: Dictionary = ModelsDB.spawn(un)
		var n = r.get("node")
		if n == null:
			print("== ", un, " 加载失败")
			continue
		print("== ", un, "  整体 ", ModelsDB.get_aabb(un).size)
		_dump(n as Node3D, 0)
		(n as Node3D).free()
	quit(0)
	return true

func _dump(n: Node, depth: int) -> void:
	var pad := "  ".repeat(depth)
	if n is VisualInstance3D:
		var vi := n as VisualInstance3D
		var b := vi.get_aabb()
		var surf := 0
		if vi is MeshInstance3D and (vi as MeshInstance3D).mesh != null:
			surf = (vi as MeshInstance3D).mesh.get_surface_count()
		print("%s- %s [%s] aabb pos=%s size=%s surf=%d" % [
			pad, n.name, n.get_class(), str(b.position), str(b.size), surf])
	else:
		print("%s- %s [%s]" % [pad, n.name, n.get_class()])
	for c in n.get_children():
		_dump(c, depth + 1)
