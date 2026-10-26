extends SceneTree
## 上线验收探针：自动巡游（清单项 10）。
##   godot --headless --path . --script res://tools/accept_patrol.gd -- --level=L0 --secs=180
## 玩家随机移动 / 随机交互 / 随机切出（切出后拉回目标层继续）。
## 记录：脚本错误（stderr 由外层日志捕获）、NaN 位置、掉出世界(y<-50)、
## 心跳停摆（外层看时间戳）。难度 peaceful、每 20s 补状态，防饿死/疯死干扰巡游。
## 退出码 0 = 巡游期间无异常。

var level_id := "L0"
var secs := 180.0
var started := false
var bad := 0
var travels := 0
var interacts := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--level="):
			level_id = a.substr(8)
		elif a.begins_with("--secs="):
			secs = float(a.substr(7))

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return false

func _rand_dir() -> String:
	var dirs := ["move_forward", "move_back", "move_left", "move_right"]
	return dirs[randi() % dirs.size()]

func _run() -> void:
	var Game = root.get_node("Game")
	var Levels = root.get_node("Levels")
	print("PATROL_BEGIN level=%s secs=%.0f" % [level_id, secs])
	var ps: PackedScene = load("res://scenes/main.tscn")
	var main: Node = ps.instantiate()
	root.add_child(main)
	# 等菜单就绪再开
	var dl := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < dl:
		await process_frame
		var menus = main.get("menus")
		if menus != null and menus.get("main_panel") != null and menus.main_panel.get_child_count() > 0:
			break
	main.start_singleplayer("peaceful", "survival", randi(), "patrol")
	dl = Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < dl:
		await process_frame
		if main.get("level") != null and main.get("player") != null \
				and is_instance_valid(main.level) and is_instance_valid(main.player):
			break
	if main.get("player") == null or not is_instance_valid(main.player):
		print("PATROL_FAIL player 未就绪")
		quit(1)
		return
	if level_id != "L0":
		await main._load_level(level_id)
		await process_frame
	var player: Node3D = main.player
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
	var next_move := 0
	var next_heartbeat := 0
	var moving := ""
	var heal_t := 0.0
	var check_t := 0.0
	var last_hp := 100.0
	while Time.get_ticks_msec() < t_end:
		await process_frame
		var now := Time.get_ticks_msec()
		# 数值体检（频率 5Hz）
		check_t += 1.0 / 60.0
		if check_t >= 0.2:
			check_t = 0.0
			if player == null or not is_instance_valid(player):
				print("PATROL_BAD player 失效")
				bad += 1
				break
			var p: Vector3 = player.global_position
			if is_nan(p.x) or is_nan(p.y) or is_nan(p.z):
				print("PATROL_BAD NaN 位置 ", p)
				bad += 1
			elif p.y < -50.0:
				print("PATROL_BAD 掉出世界 y=", p.y, " pos=", p)
				bad += 1
				player.global_position = Vector3(0.5, 1.0, 0.5)
			if Game.hp != last_hp:
				last_hp = Game.hp
		# 补状态，防 peaceful 下理智/饥饿清零打断巡游
		heal_t += 1.0 / 60.0
		if heal_t >= 20.0:
			heal_t = 0.0
			Game.add_stat("sanity", 40.0)
			Game.add_stat("hunger", 40.0)
			Game.add_stat("hp", 30.0)
		# 心跳：外层日志看是否停摆
		if now >= next_heartbeat:
			next_heartbeat = now + 10000
			print("PATROL_HEARTBEAT t_left=%.0fs pos=%s lvl=%s" % [(t_end - now) / 1000.0, player.global_position, str(Game.level_id)])
		# 随机行为
		if now >= next_move:
			next_move = now + int(randf_range(0.4, 1.6) * 1000)
			if moving != "":
				Input.action_release(moving)
				moving = ""
			var roll := randf()
			if roll < 0.12 and not main.travel_lock:
				# 随机切出：从本层出口里抽一个目标
				var fb: Array = Levels.fallback_targets(str(Game.level_id))
				if not fb.is_empty():
					var tgt: String = fb[randi() % fb.size()]
					travels += 1
					print("PATROL_TRAVEL -> ", tgt)
					main.request_travel(tgt, "noclip")
					# 等切层完成
					var tw := Time.get_ticks_msec() + 20000
					while Time.get_ticks_msec() < tw:
						await process_frame
						if not bool(main.travel_lock):
							break
					# 拉回目标层继续巡游
					if str(Game.level_id) != level_id:
						await main._load_level(level_id)
						await process_frame
						if is_instance_valid(player) == false or main.get("player") == null:
							print("PATROL_BAD 切层后 player 失效")
							bad += 1
							break
						player = main.player
			elif roll < 0.30:
				interacts += 1
				player.try_interact()
			elif roll < 0.38:
				player.velocity = Vector3(0, 5.0, 0)
			else:
				moving = _rand_dir()
				Input.action_press(moving)
				if randf() < 0.3:
					Input.action_press("sprint")
				else:
					Input.action_release("sprint")
	# 收尾
	if moving != "":
		Input.action_release(moving)
		Input.action_release("sprint")
	print("PATROL_TRAVELS=%d INTERACTS=%d" % [travels, interacts])
	if bad == 0:
		print("PATROL_END level=%s BAD=0" % level_id)
		quit(0)
	else:
		print("PATROL_END level=%s BAD=%d" % [level_id, bad])
		quit(1)
