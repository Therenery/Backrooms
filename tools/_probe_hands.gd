extends SceneTree
## 临时探针：左右手各放一件，截图看双手持物与键帽栏是否消失。

var t := 0.0
var step := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png("F:/__AI__/tmp/hands_%s.png" % n)
		print("HANDSHOT ", n)

func _put(p, slot: String, id: String) -> void:
	var arr: Array = p.slot_items(slot)
	if arr.is_empty():
		arr.append({})
	arr[0] = {"id": id, "n": 1, "meta": {}}

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 14.0:
				step = 2
				var p = get_first_node_in_group("player")
				_put(p, "hand_l", "water_bottle")
				_put(p, "hand_r", "knife")
				p.hot = 1
				p.inv_updated()
		2:
			if t > 15.5:
				step = 3
				_shot("right_knife")
				var p = get_first_node_in_group("player")
				p.hot = 0
				p.inv_updated()
		3:
			if t > 17.0:
				step = 4
				_shot("left_bottle")
				var p = get_first_node_in_group("player")
				_put(p, "hand_r", "fire_ext")
				p.hot = 1
				p.inv_updated()
		4:
			if t > 18.5:
				step = 5
				_shot("two_handed")
				return true
	return false
