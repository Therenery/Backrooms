extends SceneTree
func _init() -> void:
	var img := Image.load_from_file("F:/__AI__/tmp/l0shot/wire.png")
	if img != null:
		img.resize(1000, int(1000.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_LANCZOS)
		img.save_png("F:/__AI__/tmp/l0shot/wire_s.png")
		print("OK")
	else:
		print("FAIL")
	quit()
