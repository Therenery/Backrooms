extends SceneTree
## 临时探针：截图设置界面四个标签页 + 背包界面。

var t := 0.0
var step := 0
var _main: Node
var _su

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png("F:/__AI__/tmp/ui_%s.png" % n)
		print("UISHOT ", n)

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.0:
				step = 1
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261124, "Tester")
		1:
			if t > 15.0:
				step = 2
				_main = root.get_node_or_null("Main")
				var st = root.get_node("Settings")
				st.shadows = true
				st.post_fx = true
				st.tutorial = true
				st.subtitles = true
				_su = _main.get("settings_ui")
				_su.open_settings("menu")
				_su.tab = 0
				_su._rebuild()
		2:
			if t > 16.0:
				step = 3
				_shot("set_display")
				_su.tab = 1
				_su._rebuild()
		3:
			if t > 17.0:
				step = 4
				_shot("set_audio")
				_su.tab = 2
				_su._rebuild()
		4:
			if t > 18.0:
				step = 5
				_shot("set_controls")
				_su.tab = 3
				_su._rebuild()
		5:
			if t > 19.0:
				step = 6
				_shot("set_lang")
				_su.close_settings()
		6:
			if t > 20.0:
				step = 7
				var iv = _main.get("inventory_ui")
				iv.open(false)
		7:
			if t > 21.0:
				step = 8
				_shot("inv")
				var iv2 = _main.get("inventory_ui")
				iv2.tab = 1
				iv2._show_page()
		8:
			if t > 22.0:
				step = 9
				_shot("inv_craft")
				return true
	return false
