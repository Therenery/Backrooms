extends SceneTree

# 用骨骼静止姿势的包围盒判断模型的朝向与真实体型。
# 蒙皮网格的 mesh AABB 会被绑定姿势/根运动撑大，骨骼位置更可信。
const NAMES := [
	"res://assets/models/imported/user/user_faceling.glb",
	"res://assets/models/imported/user/user_wretch.glb",
	"res://assets/models/imported/user/user_dog.glb",
	"res://assets/models/imported/user/user_bone_thief.glb",
]

func _init() -> void:
	for p in NAMES:
		var ps := load(p)
		if ps == null:
			print("LOADFAIL ", p)
			continue
		var n: Node = ps.instantiate()
		root.add_child(n)
		var sk := _find_skel(n)
		if sk == null:
			print("NOSKEL ", p.get_file())
			n.queue_free()
			continue
		var mn := Vector3(1e9, 1e9, 1e9)
		var mx := Vector3(-1e9, -1e9, -1e9)
		var cnt := sk.get_bone_count()
		for i in range(cnt):
			var gp: Vector3 = sk.global_transform * sk.get_bone_global_rest(i).origin
			mn = mn.min(gp)
			mx = mx.max(gp)
		var s := mx - mn
		print("BONES ", p.get_file(), " n=", cnt, " size=(", snappedf(s.x, 0.01), ",", snappedf(s.y, 0.01), ",", snappedf(s.z, 0.01), ") miny=", snappedf(mn.y, 0.01))
		n.queue_free()
	quit()

func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skel(c)
		if r != null:
			return r
	return null
