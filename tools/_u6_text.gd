extends Control
## 临时探针：验证"整数缩放"能否让像素字体变清晰。跑完即删。
##
## 假设：像素字体被画布放大 2.25 倍时会重采样成噪点；
## 如果窗口用整数缩放（2 倍），12px 字形正好栅格化成 24px，应该干净。

const OUT_A := "F:/__AI__/tmp/l0shot/stretch_frac.png"
const OUT_B := "F:/__AI__/tmp/l0shot/stretch_int.png"
const MS := preload("res://scripts/ui/menu_style.gd")
const SAMPLE := "翻找储物柜  放进柜子  [E] 12px"

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Color(0.62, 0.52, 0.20)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var px := MS.pixel_font()
	var y := 40.0
	for s in [12, 14, 24]:
		var lab := Label.new()
		lab.text = str(s) + "px  " + SAMPLE
		lab.add_theme_font_size_override("font_size", int(s))
		lab.add_theme_color_override("font_color", Color(0.94, 0.98, 0.95))
		lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.88))
		lab.add_theme_constant_override("outline_size", 1 if int(s) <= 14 else 2)
		if px != null:
			lab.add_theme_font_override("font", px)
		lab.position = Vector2(40, y)
		lab.size = Vector2(1200, 40)
		add_child(lab)
		y += 46.0

	var w := get_window()
	print("STRETCH 初始 mode=", w.content_scale_mode, " stretch=", w.content_scale_stretch,
		" factor=", w.content_scale_factor, " size=", w.size, " vp=", get_viewport().get_visible_rect().size)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(OUT_A)

	# 切到整数缩放：2880x1800 / 1280x720 = 2.25 -> 取 2
	w.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
	w.content_scale_factor = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	print("STRETCH 切换后 stretch=", w.content_scale_stretch, " factor=", w.content_scale_factor,
		" vp=", get_viewport().get_visible_rect().size)
	get_viewport().get_texture().get_image().save_png(OUT_B)
	get_tree().quit()
