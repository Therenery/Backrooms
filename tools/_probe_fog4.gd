extends SceneTree
## 临时探针：从相机向黑团像素发射线，看命中什么；再换个位置看它是否固定在世界里。

var t := 0.0
var step := 0
var _main: Node
var _p
var _cam: Camera3D

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	img.save_png("F:/__AI__/tmp/fog4_%s.png" % n)
	print("FOG4 shot ", n)

func _ray(px: Vector2, tag: String) -> void:
	var from: Vector3 = _cam.project_ray_origin(px)
	var dir: Vector3 = _cam.project_ray_normal(px)
	var to: Vector3 = from + dir * 60.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF)
	var ss := _cam.get_world_3d().direct_space_state
	var hit := ss.intersect_ray(q)
	if hit.is_empty():
		print("RAY %s  miss (from %s dir %s)" % [tag, str(from), str(dir)])
		return
	print("RAY %s  hit pos=%s  collider=%s" % [tag, str(hit["position"]), str(hit["collider"])])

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
				print("FOG4 cam=", str(_cam.global_position))
				_ray(Vector2(470, 440), "blob")
				_ray(Vector2(470, 400), "blob_up")
				_ray(Vector2(500, 500), "blob_down")
				# 关掉所有阴影，看黑团是否消失
				var lstack: Array = [root]
				while not lstack.is_empty():
					var n: Node = lstack.pop_back()
					if n is Light3D:
						(n as Light3D).shadow_enabled = false
					for c in n.get_children():
						lstack.append(c)
				_shot("noshadow")
		3:
			if t > 17.2:
				return true
	return false
