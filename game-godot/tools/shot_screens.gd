extends Node
## 全界面巡检：主菜单 / 暂停 / 设置 / 死亡 / 鸣谢 各拍一张，用来查"是不是又被谁盖住了"。
##   godot --path . res://scenes/_shot_screens.tscn
## 输出 F:/__AI__/tmp/screens/<state>.png

const DIR := "F:/__AI__/tmp/screens"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
	await get_tree().create_timer(2.5).timeout
	var menus := get_tree().root.find_child("Menus", true, false)
	if menus == null:
		print("NO_MENUS")
		get_tree().quit(1)
		return
	await _shot("01_main")
	# 暂停在游戏里出现，主菜单此时是隐藏的；截图也要还原这个状态
	menus.main_panel.visible = false
	menus.show_pause(true)
	await _shot("02_pause")
	menus.show_pause(false)
	menus.main_panel.visible = true
	menus._show_settings_from("menu")
	await _shot("03_settings")
	menus.hide_all()
	await get_tree().create_timer(0.3).timeout
	menus.show_death("test", {})
	await _shot("04_death")
	menus.hide_all()
	await get_tree().create_timer(0.3).timeout
	menus._show_credits()
	await _shot("05_credits")
	print("SCREENS_DONE")
	get_tree().quit()

func _shot(nm: String) -> void:
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(DIR + "/" + nm + ".png")
	print("SHOT ", nm, " ", img.get_size())
