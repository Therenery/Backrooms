extends Node
## 开发用：截图助手。挂在 scenes/_shot.tscn 上，用正常场景流程跑游戏并截图。
##
##   godot --path . --resolution 1600x900 --scene res://scenes/_shot.tscn -- --levels L0,L10,L37
##   godot --path . --resolution 1600x900 --scene res://scenes/_shot.tscn -- --menu
##   godot --path . --fullscreen --resolution 1920x1080 --scene res://scenes/_shot.tscn -- --levels L0
##
## 输出 user://shot_<level>.png（3D 画面 + HUD）。

const SETTLE := 2.5      # 换层后等几何与光照稳定
const FADE_AT := 2.5

var t := 0.0
var stage := 0
var menu_only := false
var _main: Node
var _levels: Array = []
var _li := 0
var _current := "L0"

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var lv := ""
	for i in range(a.size()):
		if a[i] == "--level" and i + 1 < a.size():
			lv = a[i + 1]
		elif a[i] == "--levels" and i + 1 < a.size():
			lv = a[i + 1]
		elif a[i] == "--menu":
			menu_only = true
		elif a[i] == "--device" and i + 1 < a.size():
			_device_shot = a[i + 1]
		elif a[i] == "--chat":
			_chat_shot = true
		elif a[i] == "--at" and i + 1 < a.size():
			var p := str(a[i + 1]).split(",")
			if p.size() == 3:
				_shot_at = Vector3(float(p[0]), float(p[1]), float(p[2]))
				_has_at = true
		elif a[i] == "--yaw" and i + 1 < a.size():
			_shot_yaw = deg_to_rad(float(a[i + 1]))
			_has_yaw = true
		elif a[i] == "--tag" and i + 1 < a.size():
			_shot_tag = str(a[i + 1])
	if lv != "":
		_levels = lv.split(",")
	else:
		_levels = ["L0"]
	_current = str(_levels[0])
	_main = get_node_or_null("Main")
	if _main == null:
		push_warning("shot: 找不到 Main 节点")
	_devicetest = "--devicetest" in OS.get_cmdline_user_args()

## --device phone / tablet / desktop：截图前先打开这个设备界面
var _device_shot := ""
## --chat：截图前打开聊天框并打半条命令（看补全提示）
var _chat_shot := false
var _devicetest := false
## --at x,y,z：指定截图机位（世界坐标，y 取脚下地面附近）；不给就用关卡出生点
var _shot_at := Vector3.ZERO
var _has_at := false
## --yaw 角度：指定朝向（度，0 = -Z）；不给就随机
var _shot_yaw := 0.0
var _has_yaw := false
## --tag 名字：截图文件名用这个名字，默认用关卡 id
var _shot_tag := ""

func _process(delta: float) -> void:
	t += delta
	if menu_only:
		# 主菜单大标题有 1.4 秒入场淡入，截太早会拍到半透明的中间态。
		if t > 2.6:
			_capture("menu")
			_finish()
		return
	match stage:
		0:
			if t > 1.0:
				# 只开世界，先别急着换层：_load_level 是异步的（内部 await 两帧），
				# 紧跟着再调一次会和开局这次抢 level 变量，最后留在场景里的是
				# 上一层的几何 —— 截图就成了"目标层出生点 + 别的层的房间"。
				_main.start_singleplayer("normal", "creative", 20240928, "shot")
				stage = 1
		1:
			if t > 2.4:
				if _current != "L0":
					_main._load_level(_current)
				stage = 2
		2:
			# 等第一层建好
			if t > 4.0:
				_place_player()
				if "--hidemeshes" in OS.get_cmdline_user_args():
					var _hid := 0
					for _m in get_tree().get_root().find_children("*", "GeometryInstance3D", true, false):
						(_m as GeometryInstance3D).visible = false
						_hid += 1
					print("HIDEMESHES ", _hid)
				stage = 3
		3:
			if t > FADE_AT:
				get_tree().call_group("hud", "fade_in")
				stage = 5
		5:
			if t > 0.8:
				if _device_shot:
					_open_device_for_shot()
				if _chat_shot:
					_chat_demo()
				if "--tears" in OS.get_cmdline_user_args():
					var tp := Node.new()
					tp.set_script(load("res://scripts/dev/tear_probe.gd"))
					add_child(tp)
					tp.run()
				if "--inputtest" in OS.get_cmdline_user_args():
					var ip := Node.new()
					ip.set_script(load("res://scripts/dev/input_probe.gd"))
					add_child(ip)
					ip.run()
				_mouse_inject()
				stage = 6
		6:
			# 注入的事件要下一帧才会被处理，这里才读结果。
			# 设备截图要等开机动画（0.9 秒）走完，给足时间。
			if t > (6.0 if _device_shot != "" else 1.2):
				_mouse_report()
				_capture(_shot_tag if _shot_tag != "" else _current)
				stage = 7
		7:
			if t > 1.6:
				_move_begin()
				stage = 8
		8:
			# 等落地（最多再等 6 秒），落地后走 1 秒再量
			if _walking:
				_walk_t += delta
				if _walk_t > 1.0:
					_move_report()
					stage = 9
			elif t > 8.0:
				stage = 9
			else:
				_move_begin()
				if int(t * 4.0) != int((t - delta) * 4.0):
					_dump_player()
		9:
			# 下一层？
			_li += 1
			if _li < _levels.size():
				_current = str(_levels[_li])
				_main._load_level(_current)
				t = 0.0
				stage = 2
			else:
				_finish()

var _yaw0 := 0.0

## 截图用：打开聊天框、打几个示例消息、再敲半条 /tp 看补全提示
func _chat_demo() -> void:
	var chat = null
	for c in get_tree().get_nodes_in_group("ui"):
		if c.has_method("is_chat_open") and c.has_method("exec_command"):
			chat = c
	if chat == null:
		print("CHATSHOT 找不到 chat_console")
		return
	chat.open()
	chat.sys("—— 聊天与命令 ——", "#e0c080")
	chat.add_line("[color=#8fd0ff]<玩家>[/color] 这层看着有点不对劲")
	chat.sys("命令：Tab 补全 · ↑↓ 历史 · Esc 关闭", "#a0d0a0")
	chat.input.text = "/tp @s L"
	chat.input.caret_column = chat.input.text.length()
	chat._refresh_suggestions()
	print("CHATSHOT 候选数 = ", chat._sug_items.size())

## 截图前打开一个设备界面（--device phone/tablet/laptop/obj93/desktop）
func _open_device_for_shot() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	var id := "phone"
	match _device_shot:
		"tablet": id = "tablet"
		"laptop": id = "laptop"
		"obj93": id = "obj93"
		"desktop": id = ""
	if id == "":
		# 桌面机：直接开一个 reactos 界面
		for c in get_tree().get_nodes_in_group("ui"):
			if c.get("os_name") != null:
				c.open_device("reactos", "desktop")
				return
		return
	pl.give(id, 1)
	var flat: Array = pl.get_inventory()
	var idx := -1
	for i in range(flat.size()):
		if not flat[i].is_empty() and str(flat[i].get("id", "")) == id:
			idx = i
			break
	if idx >= 9:
		pl.set_flat_item(0, flat[idx].duplicate(true))
		pl.set_flat_item(idx, {})
		idx = 0
	if idx >= 0:
		pl.hot = idx
	pl.inv_updated()
	pl.use_held(false)

## 注入一批鼠标移动事件，检查玩家的视角有没有真的转。
## 如果这里 yaw 变了但用户手转没反应，说明是窗口/系统层面的指针锁定问题；
## 如果这里 yaw 也不变，说明事件路由被挡了。
func _mouse_inject() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		print("MOUSETEST 找不到 player")
		return
	_yaw0 = pl.yaw
	print("MOUSETEST mouse_mode=", Input.mouse_mode, " (CAPTURED=", Input.MOUSE_MODE_CAPTURED,
		") ui_locked=", pl.ui_locked, " focused=", get_window().has_focus(),
		" player_in_tree=", pl.is_inside_tree())
	# 顺带把"鼠标事件到底走没走到玩家"也验一遍（历史 bug：事件只到 _input）
	if _spy == null:
		_spy = Node.new()
		_spy.set_script(load("res://scripts/dev/input_spy.gd"))
		add_child(_spy)
	for i in range(12):
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(40.0, 0.0)
		ev.position = Vector2(400 + i * 40, 300)
		Input.parse_input_event(ev)

var _spy: Node

func _mouse_report() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	print("MOUSETEST yaw ", _yaw0, " -> ", pl.yaw, "  变化=", absf(pl.yaw - _yaw0))
	if _spy:
		print("MOUSETEST 事件计数 ", _spy.report())
	_key_report()

## 键盘自检：InputMap 里到底有没有把 W/A/S/D 绑到动作上
func _key_report() -> void:
	var miss: Array = []
	for a in ["move_forward", "move_back", "move_left", "move_right", "sprint", "jump", "crouch", "interact", "inventory"]:
		if not InputMap.has_action(a):
			miss.append(a)
	if miss.is_empty():
		print("KEYTEST 动作齐全；move_forward=", _keys_of("move_forward"),
			" move_back=", _keys_of("move_back"), " jump=", _keys_of("jump"))
	else:
		print("KEYTEST 【动作缺失】: ", miss)
	# 初始装备
	var pl = get_tree().get_first_node_in_group("player")
	if pl:
		var flat: Array = pl.get_inventory()
		var items: Array = []
		for i in range(9):
			var s: Dictionary = flat[i] if i < flat.size() else {}
			if not s.is_empty():
				items.append("%s×%d" % [str(s.get("id", "?")), int(s.get("n", 0))])
		print("ITEMTEST 快捷栏: ", items if not items.is_empty() else "【空】")
		var all: Array = []
		for s in flat:
			if not s.is_empty():
				all.append(str(s.get("id", "?")))
		print("ITEMTEST 背包全部: ", all)

func _keys_of(a: String) -> Array:
	var keys: Array = []
	for ev in InputMap.action_get_events(a):
		if ev is InputEventKey:
			keys.append(OS.get_keycode_string((ev as InputEventKey).physical_keycode))
	return keys

## 移动实测：按住 W 走一段，量玩家实际位移。
## 只测"按键有没有变成移动"，不测手感。必须等脚落地再测，
## 否则垂直速度会主导 move_and_slide，看起来像"没动"。
var _m0 := Vector3.ZERO
var _walk_t := 0.0
var _walking := false
var _move_wait := 0
var _move_begin_done := false

func _move_begin() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		print("MOVETEST 找不到 player")
		return
	pl.flying = false
	pl.dead = false
	# 关键：玩家刚被 _place_player() 放到地板上时，**is_on_floor() 还是 false**
	# （要等一次物理帧才知道自己站在地上）。原来这里直接 return，
	# 结果 W 根本没按下去，测试永远报"没能移动"——是**测试的假失败**，不是玩家坏了。
	# 现在改成：没落地就下一帧再试，最多等 40 帧。
	if not pl.is_on_floor():
		_move_wait += 1
		if _move_wait > 40:
			print("MOVETEST 【等不到落地】pos=", pl.global_position,
				" on_floor=false —— 需要查出生点/碰撞体")
			_move_begin_done = true
		else:
			await get_tree().physics_frame
			_move_begin()
			return
	_move_begin_done = true
	_m0 = pl.global_position
	_walk_t = 0.0
	_walking = true
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_W
	ev.pressed = true
	Input.parse_input_event(ev)
	# 直接验证动作有没有注册上（区分"按键没生效"和"移动逻辑坏了"）
	await get_tree().process_frame
	print("MOVETEST 按 W 后 动作=", Input.is_action_pressed("move_forward"),
		"  on_floor=", pl.is_on_floor())

## 打印玩家实时物理状态，用来判断"为什么落不了地"
func _dump_player() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		return
	var cap_desc := "?"
	if pl.cap:
		cap_desc = "disabled=%s shape=%s" % [pl.cap.disabled, (pl.cap.shape.get_class() if pl.cap.shape else "无")]
	print("DUMP pos=", pl.global_position, " vel=", pl.velocity,
		" on_floor=", pl.is_on_floor(), " on_wall=", pl.is_on_wall(),
		" layer=", pl.collision_layer, " mask=", pl.collision_mask,
		" cap=", cap_desc, " in_tree=", pl.is_inside_tree())
	if pl.cap and pl.cap.shape:
		var cs := pl.cap.shape as CapsuleShape3D
		if cs:
			print("     胶囊 r=", cs.radius, " h=", cs.height, " cap位置=", pl.cap.position)

func _move_report() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null or not _walking:
		return
	var up := InputEventKey.new()
	up.physical_keycode = KEY_W
	up.pressed = false
	Input.parse_input_event(up)
	_walking = false
	var d: float = Vector2(pl.global_position.x - _m0.x, pl.global_position.z - _m0.z).length()
	print("MOVETEST 按住 W 走了 ", "%.2f" % d, " 米   on_floor=", pl.is_on_floor(),
		"  ui_locked=", pl.ui_locked, "  flying=", pl.flying, "  dead=", pl.dead,
		"  动作=", Input.is_action_pressed("move_forward"))
	if d < 0.10:
		print("MOVETEST 【没能移动】——需要查 _physics_process / _input_dir")
	else:
		print("MOVETEST 移动正常")

func _place_player() -> void:
	var pl = get_tree().get_first_node_in_group("player")
	var lv = get_tree().get_first_node_in_group("level")
	if pl == null or lv == null:
		push_warning("shot: 找不到 player/level")
		return
	# 关键：射线必须**从房间内部**往下打。之前从上方 6 米开始，
	# 先命中的是天花板，于是把玩家放到天花板上，人就一直往下掉。
	# 现在从层的出生点（地面附近）往下打，命中的才是地板。
	var base: Vector3 = _shot_at if _has_at else lv.get_spawn()
	var q := PhysicsRayQueryParameters3D.create(base + Vector3(0, 0.6, 0), base + Vector3(0, -3.0, 0), 1)
	var hit: Dictionary = pl.get_world_3d().direct_space_state.intersect_ray(q)
	var floor_y: float = hit["position"].y if not hit.is_empty() else base.y
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	pl.global_position = Vector3(base.x, floor_y + 1.0, base.z)
	pl.velocity = Vector3.ZERO
	pl.rotation.y = _shot_yaw if _has_yaw else rng.randf() * TAU
	# 触发一次物理更新，让 is_on_floor() 尽快变 true
	pl.force_update_transform()

func _capture(tag: String) -> void:
	var _lvids: Array = []
	for _n in get_tree().get_nodes_in_group("level"):
		_lvids.append(str(_n.def.get("id", "?")))
	print("LEVELS in tree: ", _lvids)

	# 顺便量一下 HUD 布局（验证居中）
	var probe := Node.new()
	probe.set_script(load("res://scripts/dev/hud_probe.gd"))
	add_child(probe)
	probe.report()
	# 设备截图时报告一下设备 UI 状态
	if _device_shot != "":
		for c in get_tree().get_nodes_in_group("ui"):
			if c.get("os_name") != null:
				var lr = c.get("layer_root")
				print("DEVSHOT computer visible=", c.visible,
					" layer_root=", ("有" if lr != null else "null"),
					" boot_overlay=", c.get("boot_overlay"),
					" desktop=", c.get("desktop"))
	var img := get_viewport().get_texture().get_image()
	var path := "user://shot_" + tag + ".png"
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height(),
		" window=", DisplayServer.window_get_size(), " mode=", DisplayServer.window_get_mode())

func _finish() -> void:
	print("SHOT DONE -> ", ProjectSettings.globalize_path("user://"))
	get_tree().quit(0)
