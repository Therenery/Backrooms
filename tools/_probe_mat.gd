extends SceneTree
## 临时探针：只渲染手持物材质，快速迭代钢材质感。不加载关卡。

var t := 0.0
var IV
var _items := ["thermos", "knife", "coin", "alarm_clock"]
var _i := 0
var _root: Node3D
var _cur: Node3D

func _initialize() -> void:
	root.size = Vector2i(1200, 900)
	IV = load("res://scripts/world/item_visual.gd")
	RenderingServer.set_default_clear_color(Color(0.42, 0.38, 0.24))
	_root = Node3D.new()
	root.add_child(_root)
	var cam := Camera3D.new()
	cam.fov = 60.0
	_root.add_child(cam)
	var bg := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(6, 6)
	bg.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.28, 0.24, 0.15)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg.material_override = m
	bg.position = Vector3(0, 0, -1.6)
	_root.add_child(bg)
	_show(_items[0])

func _show(id: String) -> void:
	if _cur != null and is_instance_valid(_cur):
		_cur.queue_free()
	var mi: Node3D = IV.make_body(id)
	var bb: AABB = mi.get_meta("aabb", AABB(Vector3.ZERO, Vector3.ONE * 0.2))
	var longest: float = maxf(bb.size.x, maxf(bb.size.y, bb.size.z))
	mi.scale = Vector3.ONE * (0.17 / maxf(longest, 0.001))
	mi.position = Vector3(0, 0, -0.60)
	_root.add_child(mi)
	_cur = mi

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png("F:/__AI__/tmp/mat_%s.png" % n)
		print("MAT shot ", n)

func _process(d: float) -> bool:
	t += d
	if t > 0.6:
		_shot(_items[_i])
		_i += 1
		if _i >= _items.size():
			return true
		_show(_items[_i])
		t = 0.0
	return false
