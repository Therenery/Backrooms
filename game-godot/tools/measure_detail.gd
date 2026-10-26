extends SceneTree

# 逐网格打印 AABB，找出把整体包围盒撑大的异常节点。
const NAMES := [
	"res://assets/models/imported/user/user_wretch.glb",
	"res://assets/models/imported/user/user_dog.glb",
	"res://assets/models/imported/user/user_bone_thief.glb",
]

func _init() -> void:
	for p in NAMES:
		print("==== ", p.get_file())
		var ps := load(p)
		if ps == null:
			print("LOADFAIL")
			continue
		var n: Node = ps.instantiate()
		root.add_child(n)
		_walk(n, Transform3D.IDENTITY, 0)
		n.queue_free()
	quit()

func _walk(n: Node, xf: Transform3D, depth: int) -> void:
	var cxf := xf
	if n is Node3D:
		cxf = xf * (n as Node3D).transform
	if n is MeshInstance3D and n.mesh != null:
		var b: AABB = cxf * n.mesh.get_aabb()
		print("  mesh ", n.name, " y=", snappedf(b.size.y, 0.01), " x=", snappedf(b.size.x, 0.01), " z=", snappedf(b.size.z, 0.01), " posy=", snappedf(b.position.y, 0.01), " posz=", snappedf(b.position.z, 0.01))
	if n is Skeleton3D:
		print("  skeleton ", n.name, " bones=", (n as Skeleton3D).get_bone_count())
	for c in n.get_children():
		_walk(c, cxf, depth + 1)
