extends SceneTree
## 回归探针：右键没目标 → 轻点无动作 / 长按蓄力投掷 / 非投掷物不蓄力。
## 跑法（需要窗口，截图才有内容）：
##   godot --path <项目> --script res://tools/probe_charge_throw.gd

var t := 0.0
var step := 0
var _main: Node
var _p

func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())

func _mb(btn: int, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = pressed
	_p._unhandled_input(ev)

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
				root.get_node("Settings").reset_binds()
				# 抬到天花板，确保没有可交互目标
				_p.pitch = 1.35
				_p.head.rotation.x = _p.pitch
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_p.give("firesalt", 3)
				_p.hot = _find_slot("firesalt")
				print("CHARGETEST 手持=", _p.current_slot(), " hot=", _p.hot)
				# 轻点：按下后立刻松开，不应消耗
				_mb(MOUSE_BUTTON_RIGHT, true)
				_mb(MOUSE_BUTTON_RIGHT, false)
		2:
			if t > 16.6:
				step = 3
				print("CHARGETEST 轻点后 数量=", _count("firesalt"), " 蓄力=", _p.charge_ratio())
				# 长按：按住 0.7 秒再松
				_mb(MOUSE_BUTTON_RIGHT, true)
		3:
			if t > 17.3:
				step = 4
				print("CHARGETEST 按住 0.7s 蓄力=", _p.charge_ratio(),
					" 进度条可见=", get_first_node_in_group("hud").charge_bar.visible)
				root.get_texture().get_image().save_png("F:/__AI__/tmp/charge.png")
				_mb(MOUSE_BUTTON_RIGHT, false)
		4:
			if t > 17.9:
				step = 5
				var lv = get_first_node_in_group("level")
				var vel: Vector3 = lv._projectiles[0]["vel"] if lv._projectiles.size() > 0 else Vector3.ZERO
				print("CHARGETEST 松开后 数量=", _count("firesalt"),
					" 投射物=", lv._projectiles.size(), " 速度=", vel.length(),
					" 蓄力=", _p.charge_ratio())
				# 非投掷物（绷带）：按住也不该蓄力
				_p.give("bandage", 2)
				_p.hot = _find_slot("bandage")
				_mb(MOUSE_BUTTON_RIGHT, true)
		5:
			if t > 18.5:
				print("CHARGETEST 绷带蓄力=", _p.charge_ratio(),
					" 手持=", str(_p.current_slot().get("id", "")))
				return true
	return false

func _find_slot(id: String) -> int:
	for i in range(9):
		var s: Dictionary = _p.flat_item(i)
		if not s.is_empty() and str(s.get("id", "")) == id:
			return i
	return 0

func _count(id: String) -> int:
	var n := 0
	for i in range(9):
		var s: Dictionary = _p.flat_item(i)
		if not s.is_empty() and str(s.get("id", "")) == id:
			n += int(s.get("n", 0))
	return n
