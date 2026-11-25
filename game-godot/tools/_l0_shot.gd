extends SceneTree
## 临时截图探针：进 L0，站定后拍平视与抬头两张，用于对比参考照片。用完即删。

const OUT := "F:/__AI__/tmp/l0shot/"

var t := 0.0
var step := 0
var tag := "before"
var _main: Node
var _p

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		print("SHOT null")
		return
	img.save_png(OUT + "%s_%s.png" % [tag, n])
	print("SHOT ", tag, "_", n)

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 17.0:
				step = 2
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				if _p != null:
					_p.pitch = -0.02
					_p.head.rotation.x = _p.pitch
				_shot("eye")
		2:
			if t > 18.2:
				step = 3
				if _p != null:
					_p.pitch = 0.62
					_p.head.rotation.x = _p.pitch
				_shot("up")
		3:
			if t > 19.4:
				return true
	return false
