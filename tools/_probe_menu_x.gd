extends SceneTree
## 临时探针：截主菜单，并把窗口右上角的关闭叉裁出来放大 4 倍。

var t := 0.0
var step := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _process(d: float) -> bool:
	t += d
	if step == 0 and t > 2.0:
		step = 1
		var img: Image = root.get_texture().get_image()
		if img == null:
			print("PROBE no image")
			quit(1)
			return true
		img.save_png("F:/__AI__/tmp/menu_x.png")
		print("PROBE shot ", img.get_size())
		var win: Control = null
		for n in root.find_children("*", "Button", true, false):
			var bt := n as Button
			print("BTN ", bt.get_path(), " text=[", bt.text, "] icon=", bt.icon, " sz=", bt.icon.get_size() if bt.icon != null else Vector2i.ZERO, " rect=", bt.get_global_rect())
			if bt.icon != null and win == null and "MainPanel" in str(bt.get_path()):
				win = bt
		if win == null:
			print("PROBE no icon button")
			quit(1)
			return true
		var r: Rect2 = root.get_final_transform() * win.get_global_rect()
		print("PROBE btn rect ", r, " root ", root.size, " vp ", root.get_visible_rect().size)
		var cut := img.get_region(Rect2i(int(r.position.x) - 6, int(r.position.y) - 3, 32, 26))
		cut.resize(cut.get_width() * 8, cut.get_height() * 8, Image.INTERPOLATE_NEAREST)
		cut.save_png("F:/__AI__/tmp/crop_menu_x.png")
		print("PROBE crop ", cut.get_size())
		quit(0)
	return false

func _dump(n: Node, d: int) -> void:
	print("  ".repeat(d), n.name, " [", n.get_class(), "]")
	for c in n.get_children():
		_dump(c, d + 1)
