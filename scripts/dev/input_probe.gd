extends Node
## 开发用：真实模拟按键，检查"按 T 能不能打开聊天框、能不能打字"。
## 挂在 scenes/_shot.tscn 上，用 -- --inputtest 触发。
## 逐帧状态机（不用 await）。

var _t := 0.0
var _stage := 0
var _chat
var _main

func run() -> void:
	print("== 输入链路自检 ==")
	_main = get_parent().get_node_or_null("Main")
	if _main == null:
		_main = get_tree().root.get_node_or_null("Main")
	if _main == null:
		_main = get_tree().current_scene
		if _main != null and _main.get_parent() != null:
			var m2 = _main.get_parent().get_node_or_null("Main")
			if m2 != null:
				_main = m2
	for c in get_tree().get_nodes_in_group("ui"):
		if c.has_method("is_chat_open") and c.has_method("exec_command"):
			_chat = c
	print("  main=", _main, " 有start_singleplayer=", _main != null and _main.has_method("start_singleplayer"),
		"  chat=", _chat != null)
	_stage = 1

func _key(kc: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = kc
	ev.pressed = pressed
	ev.keycode = kc
	Input.parse_input_event(ev)

func root_gamestate():
	return get_tree().root.get_node_or_null("Game")

func _type(s: String) -> void:
	for i in range(s.length()):
		var ch := s[i]
		var ev := InputEventKey.new()
		ev.unicode = ch.unicode_at(0)
		ev.keycode = ch.unicode_at(0)
		ev.physical_keycode = ch.unicode_at(0)
		ev.pressed = true
		Input.parse_input_event(ev)
		var up := InputEventKey.new()
		up.unicode = ch.unicode_at(0)
		up.keycode = ch.unicode_at(0)
		up.physical_keycode = ch.unicode_at(0)
		up.pressed = false
		Input.parse_input_event(up)

func _process(delta: float) -> void:
	if _stage == 0:
		return
	_t += delta
	match _stage:
		1:
			if _t > 0.2:
				_stage = 2
				print("-- 直接进入游戏（跳过开场计时器）--")
				# 不走 start_singleplayer（它会等 3.2 秒才提示，测试等不完），
				# 直接模拟"已经在玩"的状态，这正是玩家按键时的状态。
				var gm = root_gamestate()
				if gm != null:
					gm.in_game = true
				if _main.get("player") == null:
					_main.call("_spawn_player")
				_main.call("_load_level", "L0")
				_main.call("capture_mouse")
		2:
			if _t > 2.0:
				_stage = 3
				print("   Game.in_game=", root_gamestate().in_game if root_gamestate() else "?")
				print("   player=", _main.get("player") != null, "  paused=", _main.get("paused"))
				print("   按 T --")
				print("   按之前：chat_open=", _chat.is_chat_open(), " mouse=", Input.mouse_mode)
				_key(KEY_T, true)
				_key(KEY_T, false)
		3:
			_stage = 4
		4:
			print("   按之后：chat_open=", _chat.is_chat_open(),
				" mouse=", Input.mouse_mode,
				" input.visible=", _chat.input.visible,
				" 有焦点=", _chat.input.has_focus())
			print("   视口 gui focus = ", get_viewport().gui_get_focus_owner())
			_stage = 5
		5:
			print("-- 模拟打字 'abc' --")
			_type("abc")
			_stage = 6
		6:
			_stage = 7
		7:
			print("   LineEdit.text = '", _chat.input.text, "'（期望 abc）")
			_stage = 8
		8:
			print("-- 测合成表 --")
			var inv = null
			for c in get_tree().get_nodes_in_group("ui"):
				if c.has_method("open_crafting"):
					inv = c
			print("   inventory_ui=", inv != null)
			if inv:
				inv.open_crafting(true)
			_stage = 9
		9:
			_stage = 10
		10:
			var inv2 = null
			for c in get_tree().get_nodes_in_group("ui"):
				if c.has_method("open_crafting"):
					inv2 = c
			var pnl = inv2.get("panel") if inv2 else null
			print("   合成表 panel.visible=", (pnl as Control).visible if pnl else "无",
				"  树内=", (pnl != null and (pnl as Node).is_inside_tree()),
				"  视口大小=", (pnl as Control).size if pnl else "-")
			_stage = 11
		11:
			print("== 完 ==")
			_stage = 0
