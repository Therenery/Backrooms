extends SceneTree

var t := 0.0
var step := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var m = load("res://scenes/main.tscn")
	if m == null:
		print("NO_SCENE"); quit(); return
	root.add_child(m.instantiate())

func _process(d: float) -> bool:
	t += d
	if step == 0 and t > 2.5:
		step = 1
		_shot("menu")
		call_group("game", "start_singleplayer", "peaceful", "survival", 20261027, "Tester")
	elif step == 1 and t > 16.0:
		step = 2
		_shot("hud")
		_focus_item()
	elif step == 2 and t > 18.0:
		step = 3
		_shot("hud_focus")
		_open_inv()
	elif step == 3 and t > 21.0:
		step = 4
		_shot("inv")
		_open_pc()
	elif step == 4 and t > 24.0:
		step = 5
		_shot("pc")
		_open_pc_window()
	elif step == 5 and t > 26.0:
		step = 6
		_shot("pc_win")
		return true
	return false

## 在准星前放一瓶杏仁水，验证交互线框与 HUD 按键提示确实会出现。
func _focus_item() -> void:
	var m = root.get_node_or_null("Main")
	if m == null:
		return
	var p = m.get("player")
	var lv = m.get("level")
	if p == null or lv == null:
		print("NO_PLAYER_OR_LEVEL")
		return
	var pos: Vector3 = p.get_camera_pos() + p.get_camera_forward() * 1.3 + Vector3(0, -0.35, 0)
	lv.spawn_pickup("almond", 1, pos, {})
	# 物品 0.6 秒后会落到地面；把视角压到脚边，才看得到"低头捡东西"这条路径
	p.pitch = -0.89
	p.head.rotation.x = p.pitch
	print("FOCUS_ITEM")

func _open_pc() -> void:
	var m = root.get_node_or_null("Main")
	if m == null:
		print("NO_MAIN")
		return
	var ui = m.get("inventory_ui")
	if ui != null:
		ui.close()
	var pc = m.get("computer_ui")
	if pc == null:
		print("NO_PC_UI")
		return
	pc.open_computer("backrom", "desktop")
	print("PC_OPENED")

func _open_pc_window() -> void:
	var m = root.get_node_or_null("Main")
	if m == null:
		return
	var pc = m.get("computer_ui")
	if pc != null and pc.has_method("_open_wiki"):
		pc.call("_open_wiki")
		print("PC_WINDOW_OPENED")

func _open_inv() -> void:
	var m = root.get_node_or_null("Main")
	if m == null:
		print("NO_MAIN")
		return
	var ui = m.get("inventory_ui")
	if ui == null:
		print("NO_INV_UI")
		return
	ui.open(false)
	print("INV_OPENED")

func _shot(n: String) -> void:
	var img: Image = root.get_texture().get_image()
	var p := "F:/__AI__/tmp/ui_%s.png" % n
	img.save_png(p)
	print("SHOT ", n, " ", img.get_width(), "x", img.get_height())
