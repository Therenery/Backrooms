extends SceneTree
func _initialize() -> void:
	var img := Image.load_from_file("F:/__AI__/tmp/fog4_a.png")
	if img == null:
		print("PX load fail"); quit(); return
	var w := img.get_width()
	var h := img.get_height()
	# 把画面切成 40x40 的格子，算每格平均亮度，找出最暗的 12 格
	var gs := 40
	var cells: Array = []
	for gy in range(int(h / gs)):
		for gx in range(int(w / gs)):
			var sum := 0.0
			var n := 0
			for y in range(gy * gs, (gy + 1) * gs, 4):
				for x in range(gx * gs, (gx + 1) * gs, 4):
					var c := img.get_pixel(x, y)
					sum += c.r * 0.299 + c.g * 0.587 + c.b * 0.114
					n += 1
			cells.append([sum / float(n), gx, gy])
	cells.sort_custom(func(a, b): return a[0] < b[0])
	print("PX darkest cells (lum, px_center):")
	for i in range(14):
		var c = cells[i]
		print("PX  lum=%.3f  px=(%d, %d)" % [c[0], c[1] * gs + gs / 2, c[2] * gs + gs / 2])
	quit()
