extends SceneTree

# 一次性工具：把 assets/models/imported/user/ 下新增的实体模型实例化，
# 打印 AABB 尺寸，用来反推缩放系数（目标高度 / 实测高度）。
# 用法：godot --headless --path <项目> --script res://tools/measure_models.gd

const NAMES := [
	"res://assets/models/imported/user/user_faceling.glb",
	"res://assets/models/imported/user/user_wretch.glb",
	"res://assets/models/imported/user/user_dog.glb",
	"res://assets/models/imported/user/user_bone_thief.glb",
]

func _init() -> void:
	for p in NAMES:
		if not ResourceLoader.exists(p):
			print("MISSING ", p)
			continue
		var ps := load(p)
		if ps == null:
			print("LOADFAIL ", p)
			continue
		var n: Node = ps.instantiate()
		root.add_child(n)
		var box := _aabb(n, Transform3D.IDENTITY)
		print("SIZE ", p.get_file(), " x=", snappedf(box.size.x, 0.01), " y=", snappedf(box.size.y, 0.01), " z=", snappedf(box.size.z, 0.01), " miny=", snappedf(box.position.y, 0.01))
		n.queue_free()
	quit()

func _aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	if n is MeshInstance3D and n.mesh != null:
		var b: AABB = xf * n.mesh.get_aabb()
		out = b
		first = false
	for c in n.get_children():
		var cxf := xf
		if c is Node3D:
			cxf = xf * (c as Node3D).transform
		var cb := _aabb(c, cxf)
		if cb.size == Vector3.ZERO:
			continue
		if first:
			out = cb
			first = false
		else:
			out = out.merge(cb)
	return out
