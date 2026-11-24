extends SceneTree
## 临时探针：手持金属件的外观（不锈钢反射是否成立）。

var t := 0.0
var step := 0
var _main: Node
var _p
var _list := ["almond", "knife", "presses", "alarm_clock", "lighter", "fire_axe", "fire_ext", "radio", "glowstick", "squirt", "dynamite", "gasoline"]
var _i := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		print("STEEL shot null ", n)
		return
	img.save_png("F:/__AI__/tmp/steel_%s.png" % n)
	print("STEEL shot ", n)

func _hold(id: String) -> void:
	_p.set_flat_item(0, {"id": id, "n": 1, "meta": {}})
	_p.hot = 0
	_p.inv_updated()

func _process(d: float) -> bool:
	t += d
	if step == 0:
		if t > 2.0:
			step = 1
			call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
	elif step == 1:
		if t > 16.0:
			step = 2
			_main = root.get_node_or_null("Main")
			_p = _main.get("player")
			_p.pitch = -0.42
			_p.head.rotation.x = _p.pitch
			_i = 0
			_hold(_list[0])
	elif step == 2:
		if t > 16.8 + 0.9 * _i:
			_shot(_list[_i])
			_i += 1
			if _i >= _list.size():
				return true
			_hold(_list[_i])
	return false
