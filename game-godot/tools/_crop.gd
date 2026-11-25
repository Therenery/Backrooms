extends SceneTree
## 临时探针：裁切 + 最近邻放大手持区域，便于肉眼检查模型细节。

func _initialize() -> void:
	var jobs := [
		["kit_knife.png", "crop_knife.png", Rect2i(1020, 600, 200, 240)],
		["kit_fire_axe.png", "crop_fire_axe.png", Rect2i(1020, 600, 200, 240)],
		["kit_notebook_item.png", "crop_notebook.png", Rect2i(1000, 560, 260, 300)],
		["kit_fire_ext.png", "crop_fire_ext.png", Rect2i(980, 540, 300, 340)],
		["kit_suitcase.png", "crop_suitcase.png", Rect2i(960, 520, 340, 380)],
		["kit_laptop.png", "crop_laptop.png", Rect2i(980, 540, 300, 340)],
		["kit_thermos.png", "crop_thermos.png", Rect2i(1020, 600, 200, 240)],
		["kit_lighter.png", "crop_lighter.png", Rect2i(1020, 600, 200, 240)],
		["ui_inv.png", "crop_doll.png", Rect2i(1030, 155, 180, 430)],
		["mat_thermos.png", "crop_m_thermos.png", Rect2i(745, 375, 130, 175)],
		["mat_coin.png", "crop_m_coin.png", Rect2i(765, 415, 90, 90)],
		["mat_alarm_clock.png", "crop_m_clock.png", Rect2i(710, 340, 200, 230)],
	]
	for j in jobs:
		var src := "F:/__AI__/tmp/" + str(j[0])
		var img := Image.load_from_file(src)
		if img == null:
			print("CROP fail ", src)
			continue
		var r: Rect2i = j[2]
		r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var cut := img.get_region(r)
		cut.resize(cut.get_width() * 3, cut.get_height() * 3, Image.INTERPOLATE_NEAREST)
		cut.save_png("F:/__AI__/tmp/" + str(j[1]))
		print("CROP ", j[1], " ", cut.get_size())
	quit()
