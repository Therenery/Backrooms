extends SceneTree
## 临时探针：握持档位表 + 开局背包 + 手持真模型截图。

var t := 0.0
var step := 0
var _main: Node
var _p
var _list := ["fire_ext", "suitcase", "fire_axe", "knife", "laptop", "notebook_item", "thermos", "almond", "water_bottle", "crafting_kit", "lighter"]
var _i := 0
var IV

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	IV = load("res://scripts/world/item_visual.gd")
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	img.save_png("F:/__AI__/tmp/kit_%s.png" % n)
	print("KIT shot ", n)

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
				# 打印全物品握持档位
				var items := root.get_node("Items")
				var ids: Array = items.all_ids()
				ids.sort()
				var one: Array = []
				var two: Array = []
				var none: Array = []
				for id in ids:
					var g: int = IV.grip(str(id))
					match g:
						0:
							one.append(str(id))
						1:
							two.append(str(id))
						_:
							none.append(str(id))
				print("GRIP one=%d %s" % [one.size(), str(one)])
				print("GRIP two=%d %s" % [two.size(), str(two)])
				print("GRIP none=%d %s" % [none.size(), str(none)])
				root.get_node("Settings").starter_kit = true
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 16.0:
				step = 2
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				_p.pitch = -0.42
				_p.head.rotation.x = _p.pitch
				print("KIT inv_total=%d used=%d" % [_p.inv_total_capacity(), _p.inv_used()])
				for slot in ["hand_l", "hand_r", "pocket_0", "pocket_1", "back", "chest"]:
					var arr: Array = _p.slot_items(slot)
					var desc := []
					for s in arr:
						if s.is_empty():
							desc.append("-")
						else:
							desc.append("%s x%d" % [str(s.get("id", "")), int(s.get("n", 1))])
					print("KIT slot %-9s [%s]" % [slot, ", ".join(desc)])
				_shot("spawn")
				_hold(_list[0])
		2:
			if t > 16.8 + 0.9 * _i:
				_shot(_list[_i])
				_i += 1
				if _i >= _list.size():
					return true
				_hold(_list[_i])
	return false
