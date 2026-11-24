extends SceneTree
## 临时探针：分层关闭可疑对象，定位柱子旁那团黑色。
##   a = 原样
##   b = 关掉空气层的 Dust
##   c = 关掉所有 QuadMesh 贴片（污渍/油渍/水渍）

var t := 0.0
var step := 0
var _main: Node
var _p

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	img.save_png("F:/__AI__/tmp/fog3_%s.png" % n)
	print("FOG3 shot ", n)

func _hide_quads() -> int:
	var stack: Array = [root]
	var n_hid := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var m = (n as MeshInstance3D).mesh
			if m is QuadMesh:
				(n as Node3D).visible = false
				n_hid += 1
		for c in n.get_children():
			stack.append(c)
	return n_hid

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
				_shot("a")
		2:
			if t > 16.6:
				step = 3
				var dust := root.find_child("Dust", true, false)
				print("FOG3 dust=", str(dust))
				if dust != null:
					(dust as Node3D).visible = false
				_shot("b")
		3:
			if t > 17.2:
				step = 4
				var n := _hide_quads()
				print("FOG3 hid_quads=", n)
				_shot("c")
		4:
			if t > 17.8:
				return true
	return false
