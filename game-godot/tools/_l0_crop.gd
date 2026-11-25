extends SceneTree
## 临时裁剪探针：把参考图局部放大存成 png，方便看清花纹。用完即删。

func _init() -> void:
	var base := "//wsl.localhost/Ubuntu/tmp/agent-level0/"
	var out := "res://tools/_l0tmp/"
	var img := Image.load_from_file(base + "OGLevel0.jpg")
	img.convert(Image.FORMAT_RGB8)
	_crop(img, Rect2i(560, 150, 80, 80), out + "crop_wall.png", 8)
	_crop(img, Rect2i(150, 85, 80, 55), out + "crop_wall_far.png", 8)
	_crop(img, Rect2i(250, 5, 120, 50), out + "crop_ceil.png", 6)
	_crop(img, Rect2i(180, 30, 120, 20), out + "crop_light.png", 6)
	_crop(img, Rect2i(300, 330, 100, 80), out + "crop_carpet.png", 6)
	var im2 := Image.load_from_file(base + "fCf51TQ.jpg")
	im2.convert(Image.FORMAT_RGB8)
	_crop(im2, Rect2i(1500, 150, 120, 120), out + "crop_wall2.png", 6)
	_crop(im2, Rect2i(200, 40, 200, 120), out + "crop_ceil2.png", 4)
	print("done")
	quit()

func _crop(img: Image, r: Rect2i, path: String, scale: int) -> void:
	var c := img.get_region(r)
	c.resize(r.size.x * scale, r.size.y * scale, Image.INTERPOLATE_NEAREST)
	c.save_png(path)
	print("saved ", path, " ", c.get_width(), "x", c.get_height())
