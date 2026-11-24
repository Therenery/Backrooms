extends SceneTree
## 临时探针：主菜单叉号 + 几种手持物外观。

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
		print("UIFIX shot null ", n)
		return
	img.save_png("F:/__AI__/tmp/uifix_%s.png" % n)
	print("UIFIX shot ", n)

func _hold(id: String) -> void:
	_p.set_flat_item(0, {"id": id, "n": 1, "meta": {}})
	_p.hot = 0
	_p.inv_updated()

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				_shot("menu")
		1:
			if t > 2.4:
				step = 2
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		2:
			if t > 16.0:
				step = 3
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				_p.pitch = -0.55
				_p.head.rotation.x = _p.pitch
				_hold("level_key")
		3:
			if t > 16.8:
				step = 4
				_shot("key")
				_hold("phone")
		4:
			if t > 17.4:
				step = 5
				_shot("phone")
				_hold("paper_note")
		5:
			if t > 18.0:
				step = 6
				_shot("note")
				_hold("tool")
		6:
			if t > 18.6:
				step = 7
				_shot("tool")
				return true
	return false
