extends SceneTree
## 临时工具（u5）：裁一块并放大，用来看清截图里的局部细节。
##   --script res://tools/_u5_crop.gd -- <src.png> <dst.png> x,y,w,h [scale]

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 4:
		print("usage: src dst x,y,w,h [scale]")
		quit(1)
		return
	var img := Image.load_from_file(str(a[0]))
	if img == null:
		print("load fail ", a[0])
		quit(1)
		return
	var p := str(a[2]).split(",")
	var r := Rect2i(int(p[0]), int(p[1]), int(p[2]), int(p[3]))
	r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var cut := img.get_region(r)
	var sc := 1
	if a.size() >= 5:
		sc = int(a[4])
	if sc > 1:
		cut.resize(cut.get_width() * sc, cut.get_height() * sc, Image.INTERPOLATE_NEAREST)
	cut.save_png(str(a[1]))
	print("CROP ", a[1], " ", cut.get_size())
	quit(0)
