extends SceneTree
## 临时探针：反查屏幕上两处异常区域分别是什么物体。
##   黑矩形  ~ (1110, 720)
##   模糊黑团 ~ (465, 590)

var t := 0.0
var step := 0
var _main: Node
var _p
var _cam: Camera3D
var _done := false

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	img.save_png("F:/__AI__/tmp/fog2_%s.png" % n)
	print("FOG2 shot ", n)

func _probe(px: Vector2, tag: String) -> void:
	var stack: Array = [root]
	var best: Array = []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
			var mi := n as MeshInstance3D
			var aabb: AABB = mi.get_aabb()
			var c: Vector3 = mi.global_transform * aabb.get_center()
			if _cam.is_position_behind(c):
				pass
			else:
				var sp: Vector2 = _cam.unproject_position(c)
				var d := sp.distance_to(px)
				if d < 90.0:
					var mat := mi.get_active_material(0)
					var info := ""
					if mat is StandardMaterial3D:
						var sm := mat as StandardMaterial3D
						info = " albedo=%s tex=%s transp=%d" % [str(sm.albedo_color), str(sm.albedo_texture), sm.transparency]
					best.append([d, "%s cls=%s mesh=%s pos=%s%s" % [mi.name, mi.get_class(), str(mi.mesh), str(mi.global_position), info]])
		for ch in n.get_children():
			stack.append(ch)
	best.sort_custom(func(a, b): return a[0] < b[0])
	print("PROBE %s  hits=%d" % [tag, best.size()])
	for i in range(mini(best.size(), 6)):
		print("   d=%.0f  %s" % [best[i][0], best[i][1]])

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 16.0:
				step = 2
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				_p.pitch = -0.42
				_p.head.rotation.x = _p.pitch
				_cam = _p.get("cam")
				_shot("a")
		2:
			if t > 16.6:
				step = 3
				print("CAM pos=", str(_cam.global_position))
				_probe(Vector2(1110, 720), "black_rect")
				_probe(Vector2(465, 590), "fog_blob")
				# 手里拿着什么
				var s = _p.current_slot()
				print("HELD slot=", str(s))
		3:
			if t > 17.2:
				return true
	return false
