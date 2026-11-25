extends SceneTree
## 临时验证：互动默认右键 / E 开背包 / 鼠标释放 / Esc 关背包 / Esc 暂停。
## 本机会残留旧的 user://settings.cfg，开跑前先在内存里重置成默认绑定。

var t := 0.0
var step := 0
var _main: Node
var _p

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _key(kc: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = kc
	ev.keycode = kc
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _mouse(btn: int, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _process(d: float) -> bool:
	t += d
	match step:
		0:
			if t > 2.5:
				step = 1
				call_group("game", "start_singleplayer", "peaceful", "survival", 20261027, "Tester")
		1:
			if t > 16.0:
				step = 2
				_main = root.get_node_or_null("Main")
				_p = _main.get("player")
				print("LOADED BINDS:")
				_dump_binds()
				root.get_node("Settings").reset_binds()
				_fill()
				# 视角抬到天花板，确保没有可交互目标
				_p.pitch = 1.35
				_p.head.rotation.x = _p.pitch
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_dump_binds()
				print("BEFORE RMB: inv=", _inv_open(), " mouse=", Input.mouse_mode,
					" target=", _p.interact_target(true))
				_mouse(MOUSE_BUTTON_RIGHT, true)
				_mouse(MOUSE_BUTTON_RIGHT, false)
		2:
			if t > 16.9:
				step = 3
				print("AFTER RMB: inv=", _inv_open(), " mouse=", Input.mouse_mode)
				print("BEFORE E: inv=", _inv_open(), " target=", _p.interact_target(true))
				_key(KEY_E, true)
				_key(KEY_E, false)
		3:
			if t > 18.1:
				step = 4
				print("AFTER E: inv=", _inv_open(), " mouse=", Input.mouse_mode,
					" ui_locked=", _p.ui_locked)
				var img: Image = root.get_texture().get_image()
				img.save_png("F:/__AI__/tmp/inv_icons.png")
				print("SHOT inv_icons")
				_key(KEY_ESCAPE, true)
				_key(KEY_ESCAPE, false)
		4:
			if t > 19.3:
				step = 5
				print("AFTER ESC: inv=", _inv_open(), " mouse=", Input.mouse_mode,
					" paused=", _main.get("paused"))
				_key(KEY_ESCAPE, true)
				_key(KEY_ESCAPE, false)
		5:
			if t > 20.5:
				print("AFTER ESC2: paused=", _main.get("paused"),
					" mouse=", Input.mouse_mode, " ui_locked=", _p.ui_locked)
				return true
	return false

func _inv_open() -> bool:
	var ui = _main.get("inventory_ui")
	return ui != null and ui.is_open()

## 打印互动 / 背包的实际绑定，确认右键写进了 InputMap。
func _dump_binds() -> void:
	var s = root.get_node_or_null("Settings")
	if s == null:
		return
	print("BIND interact=", s.binds.get("interact", []), " inventory=", s.binds.get("inventory", []))
	print("BIND TEXT interact=", s.bind_text("interact"), " inventory=", s.bind_text("inventory"))
	for ev in InputMap.action_get_events("interact"):
		print("  interact event: ", ev.as_text())

func _fill() -> void:
	_p.equip_container("back", "backpack")
	var ids := [
		"water_bottle", "ration", "bandage", "pills",
		"flashlight", "battery_aa", "level_key", "gas_mask",
		"rope", "fire_axe", "fire_ext", "paper_note",
	]
	for id in ids:
		_p.give(id, 1)
	_p.inv_updated()
	print("FILLED")
