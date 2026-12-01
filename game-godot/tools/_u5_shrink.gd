extends SceneTree

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 3:
		print("usage: -- <src> <dst> <width>")
		quit(2)
		return
	var src := String(a[0])
	var dst := String(a[1])
	var w := int(a[2])
	var img := Image.load_from_file(src)
	if img == null:
		print("FAIL load ", src)
		quit(3)
		return
	var h := int(float(w) * float(img.get_height()) / float(img.get_width()))
	img.resize(w, h, Image.INTERPOLATE_LANCZOS)
	img.save_png(dst)
	print("OK ", dst, " ", w, "x", h)
	quit(0)
