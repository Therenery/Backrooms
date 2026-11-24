extends SceneTree
## 临时：把两张墙纸贴图缩成 512 预览。跑完即删。

func _init() -> void:
	var pairs := [
		["res://assets/textures/yellow_wallpaper_diff_1k.jpg", "F:/__AI__/tmp/l0shot/tex_yellow.png"],
		["res://assets/textures/wallpaper/albedo.png", "F:/__AI__/tmp/l0shot/tex_l0.png"],
	]
	for p in pairs:
		var img := Image.load_from_file(str(p[0]))
		if img == null:
			print("读不到 ", p[0])
			continue
		img.resize(512, 512, Image.INTERPOLATE_BILINEAR)
		img.save_png(str(p[1]))
		print("OK ", p[1])
	quit()
