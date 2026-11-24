extends SceneTree
## 临时采样探针：读参考图，打印各区域平均色。用完即删。

func _init() -> void:
	var files := {
		"OGLevel0": "//wsl.localhost/Ubuntu/tmp/agent-level0/OGLevel0.jpg",
		"fCf51TQ": "//wsl.localhost/Ubuntu/tmp/agent-level0/fCf51TQ.jpg",
	}
	var regions := {
		"OGLevel0": {
			"wall_near_right": Rect2i(520, 120, 90, 260),
			"wall_far": Rect2i(150, 80, 150, 70),
			"wall_pillar_left": Rect2i(20, 60, 80, 120),
			"ceiling": Rect2i(250, 8, 170, 45),
			"ceiling_far": Rect2i(330, 40, 90, 28),
			"light": Rect2i(196, 32, 94, 12),
			"carpet_near": Rect2i(200, 380, 250, 90),
			"carpet_mid": Rect2i(200, 280, 220, 50),
			"carpet_far": Rect2i(300, 215, 120, 25),
			"baseboard": Rect2i(0, 328, 90, 10),
		},
		"fCf51TQ": {
			"wall_right": Rect2i(1300, 200, 400, 600),
			"wall_left": Rect2i(60, 60, 180, 400),
			"ceiling": Rect2i(300, 20, 500, 120),
			"light": Rect2i(590, 10, 380, 40),
			"carpet": Rect2i(300, 700, 600, 300),
			"baseboard_left": Rect2i(0, 690, 180, 40),
		},
	}
	for k in files:
		var img := Image.load_from_file(files[k])
		if img == null:
			print("FAIL load ", files[k])
			continue
		img.convert(Image.FORMAT_RGB8)
		print("== %s %dx%d" % [k, img.get_width(), img.get_height()])
		for r in regions[k]:
			var rect: Rect2i = regions[k][r]
			var sum := Vector3.ZERO
			var n := 0
			for y in range(rect.position.y, min(rect.position.y + rect.size.y, img.get_height())):
				for x in range(rect.position.x, min(rect.position.x + rect.size.x, img.get_width())):
					var c := img.get_pixel(x, y)
					sum += Vector3(c.r, c.g, c.b)
					n += 1
			if n == 0:
				continue
			var avg := sum / float(n)
			print("  %-18s srgb=(%.3f, %.3f, %.3f)  #%02x%02x%02x" % [
				r, avg.x, avg.y, avg.z,
				int(avg.x * 255.0), int(avg.y * 255.0), int(avg.z * 255.0)])
	quit()
