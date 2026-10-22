extends SceneTree
## 开发用：把程序化 PBR 表面渲染成一张预览图，检查贴图质量。
## godot --headless --path . --script res://tools/tex_preview.gd
## 输出 user://tex_preview.png（albedo | normal | roughness 三列）

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var kinds := ["wallpaper", "carpet", "ceiling", "tile", "concrete", "asphalt", "wood", "brick"]
	var bases := {
		"wallpaper": Color(0.80, 0.74, 0.46),
		"carpet": Color(0.62, 0.56, 0.36),
		"ceiling": Color(0.88, 0.87, 0.82),
		"tile": Color(0.72, 0.76, 0.74),
		"concrete": Color(0.55, 0.55, 0.54),
		"asphalt": Color(0.22, 0.22, 0.23),
		"wood": Color(0.45, 0.32, 0.20),
		"brick": Color(0.52, 0.36, 0.30),
	}
	var s := 256
	var cols := 3
	var sheet := Image.create(s * cols, s * kinds.size(), false, Image.FORMAT_RGB8)
	for i in range(kinds.size()):
		var k: String = kinds[i]
		var surf: Dictionary = Geom.surface(k, bases[k], 1234 + i, s)
		var a: Image = (surf["albedo"] as ImageTexture).get_image()
		var n: Image = (surf["normal"] as ImageTexture).get_image()
		var r: Image = (surf["rough"] as ImageTexture).get_image()
		a.convert(Image.FORMAT_RGB8)
		n.convert(Image.FORMAT_RGB8)
		r.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(a, Rect2i(0, 0, s, s), Vector2i(0, i * s))
		sheet.blit_rect(n, Rect2i(0, 0, s, s), Vector2i(s, i * s))
		sheet.blit_rect(r, Rect2i(0, 0, s, s), Vector2i(s * 2, i * s))
	sheet.save_png("user://tex_preview.png")
	print("TEXPREVIEW -> ", ProjectSettings.globalize_path("user://tex_preview.png"))
	quit(0)
	return true
