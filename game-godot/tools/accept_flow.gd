extends SceneTree
## 上线验收探针：启动计时 / 主菜单→L0→退菜单流程 / Alt+F4 存档 / 续档完整性
## （清单项 1/2/3/7）。用法：
##   godot --headless --path . --script res://tools/accept_flow.gd -- --mode=boot
##   ... -- --mode=close_sim     （模拟 Alt+F4：走 WM_CLOSE_REQUEST 保存退出）
##   ... -- --mode=verify        （重开进程读档，逐字段核对 boot 期写入的期望值）
## boot / close_sim 结束时把期望值写进 user://accept_expect.json。
## 退出码 0 = 本模式全部通过。

var mode := "boot"
var started := false
var t0 := 0
var fails: Array = []

const WORLD := "accept_a"
const EXPECT := "user://accept_expect.json"

func _initialize() -> void:
	t0 = Time.get_ticks_usec()
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--mode="):
			mode = a.substr(7)

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return false

func _fail(msg: String) -> void:
	fails.append(msg)
	print("  FAIL: ", msg)

func _wait_menu_ready(main: Node, deadline_ms := 30000) -> bool:
	var dl := Time.get_ticks_msec() + deadline_ms
	while Time.get_ticks_msec() < dl:
		await process_frame
		var menus = main.get("menus")
		if menus != null and menus.get("main_panel") != null \
				and menus.main_panel is Control and menus.main_panel.get_child_count() > 0:
			return true
	return false

func _wait_in_game(main: Node, deadline_ms := 60000) -> bool:
	var dl := Time.get_ticks_msec() + deadline_ms
	while Time.get_ticks_msec() < dl:
		await process_frame
		if main.get("level") != null and main.get("player") != null \
				and is_instance_valid(main.level) \
				and is_instance_valid(main.player) \
				and main.player.global_position.length() > 0.0:
			await physics_frame
			await physics_frame
			return true
	return false

func _boot_to_menu() -> Node:
	var t_start := Time.get_ticks_usec()
	var ps: PackedScene = load("res://scenes/main.tscn")
	if ps == null:
		_fail("main.tscn 无法加载")
		return null
	var main: Node = ps.instantiate()
	root.add_child(main)
	var ok := await _wait_menu_ready(main)
	if not ok:
		_fail("主菜单 30s 内未就绪")
		return main
	var ms := float(Time.get_ticks_usec() - t_start) / 1000.0
	var cold := float(Time.get_ticks_usec() - t0) / 1000.0
	print("MENU_READY_MS(场景实例化起)=%.0f" % ms)
	print("MENU_READY_MS(进程内冷启动,含autoload)=%.0f" % cold)
	return main

func _write_expect(main: Node) -> void:
	var g = root.get_node("Game")
	var data := {
		"world": WORLD,
		"level": str(g.level_id),
		"pos": [main.player.global_position.x, main.player.global_position.y, main.player.global_position.z],
		"hp": g.hp, "hunger": g.hunger, "sanity": g.sanity, "stamina": g.stamina,
		"inv": main.player.get_inventory(),
		"explored": g.explored.keys(),
	}
	var f := FileAccess.open(EXPECT, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _run() -> void:
	print("ACCEPT_FLOW mode=", mode)
	var Game = root.get_node("Game")
	var Saves = root.get_node("Saves")
	var main: Node = await _boot_to_menu()
	if main == null:
		_finish()
		return

	if mode == "boot":
		# ---- 主菜单 → 单人 → 进 L0 ----
		main.start_singleplayer("normal", "survival", 424242, WORLD)
		if not await _wait_in_game(main):
			_fail("进入游戏 60s 内未就绪")
			_finish()
			return
		await process_frame
		if str(Game.level_id) != "L0":
			_fail("开局层不是 L0: " + str(Game.level_id))
		var pp: Vector3 = main.player.global_position
		if is_nan(pp.x) or is_nan(pp.y) or is_nan(pp.z) or pp.y < -1.0:
			_fail("玩家出生位置异常: " + str(pp))
		# ---- 走到 L1，让"已探索层"有两层记录 ----
		await main._load_level("L1")
		await process_frame
		if str(Game.level_id) != "L1":
			_fail("切层到 L1 失败: " + str(Game.level_id))
		# ---- 改状态、塞背包 ----
		Game.hp = 66.0
		Game.hunger = 55.0
		Game.sanity = 77.0
		Game.stamina = 33.0
		main.player.give("almond", 3)
		main.player.give("ration", 2)
		main.player.global_position += Vector3(1.5, 0.0, 0.7)
		_write_expect(main)
		# ---- 退出到菜单（会再自动存一次档）----
		main.quit_to_menu(true)
		await process_frame
		if not await _wait_menu_ready(main):
			_fail("退出到主菜单后菜单未就绪")
		if main.get("player") != null and is_instance_valid(main.player):
			_fail("退到菜单后玩家节点未被释放")
		if main.get("level") != null and is_instance_valid(main.level):
			_fail("退到菜单后层级节点未被释放")
		print("FLOW_MENU_TO_GAME_TO_MENU_OK" if fails.is_empty() else "FLOW_HAS_FAILS")
		_finish()
		return

	if mode == "close_sim":
		main.start_singleplayer("normal", "survival", 424242, WORLD)
		if not await _wait_in_game(main):
			_fail("进入游戏 60s 内未就绪")
			_finish()
			return
		Game.hp = 41.0
		Game.hunger = 63.0
		Game.sanity = 52.0
		main.player.give("bandage", 1)
		_write_expect(main)
		var f := FileAccess.open(EXPECT + ".bak", FileAccess.WRITE)
		f.close()
		# Alt+F4 等价路径：窗口关闭请求 → _notification 里保存并退出
		print("CLOSE_SIM_SENDING")
		main._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		# 走到这就说明没退（quit 被跳过）
		await process_frame
		print("CLOSE_SIM_STILL_ALIVE_AFTER_CLOSE")
		_finish()
		return

	if mode == "verify":
		var ef := FileAccess.open(EXPECT, FileAccess.READ)
		if ef == null:
			_fail("期望文件缺失: " + EXPECT)
			_finish()
			return
		var exp: Dictionary = JSON.parse_string(ef.get_as_text())
		ef.close()
		# 第一段：直接读档文件核对
		var data: Dictionary = Saves.load_game(WORLD)
		if data.is_empty():
			_fail("存档文件不存在或损坏: " + WORLD)
			_finish()
			return
		_cmp_eq("层号", str(data.get("level", "")), str(exp.get("level", "")))
		_cmp_eq("血量", float(data.get("hp", -1)), float(exp.get("hp", -2)))
		_cmp_eq("饥饿", float(data.get("hunger", -1)), float(exp.get("hunger", -2)))
		_cmp_eq("理智", float(data.get("sanity", -1)), float(exp.get("sanity", -2)))
		var spos: Array = data.get("pos", [])
		var epos: Array = exp.get("pos", [])
		if spos.size() == 3 and epos.size() == 3:
			var dv := Vector3(spos[0], spos[1], spos[2]).distance_to(Vector3(epos[0], epos[1], epos[2]))
			if dv > 0.05:
				_fail("坐标偏差 %.3f" % dv)
			else:
				print("  PASS: 坐标 (偏差 %.4f)" % dv)
		else:
			_fail("坐标字段缺失")
		# 背包
		var want := {}
		for it in exp.get("inv", []):
			if typeof(it) == TYPE_DICTIONARY and str(it.get("id", "")) != "":
				want[str(it["id"])] = want.get(str(it["id"]), 0) + int(it.get("n", 1))
		# 新存档的背包是槽位字典，旧档的 inventory 是扁平数组：都摊平再计数。
		var got := {}
		var flat: Array = []
		var saved = data.get("inv", null)
		if typeof(saved) == TYPE_DICTIONARY:
			for slot in saved.keys():
				var entry = saved[slot]
				if typeof(entry) == TYPE_DICTIONARY:
					var items = entry.get("items", [])
					if typeof(items) == TYPE_ARRAY:
						flat.append_array(items)
		else:
			flat = data.get("inventory", [])
		for it2 in flat:
			if typeof(it2) == TYPE_DICTIONARY and str(it2.get("id", "")) != "":
				got[str(it2["id"])] = got.get(str(it2["id"]), 0) + int(it2.get("n", 1))
		for k in want.keys():
			if int(got.get(k, -1)) != int(want[k]):
				_fail("背包缺项/数量错: %s 想要 %d 实得 %d" % [k, want[k], got.get(k, -1)])
		print("  PASS: 背包核对完成，共 %d 种物品" % want.size())
		# 已探索层
		var exp_looked := {}
		for l in exp.get("explored", []):
			exp_looked[str(l)] = true
		var got_looked := {}
		for l2 in data.get("explored", []):
			got_looked[str(l2)] = true
		for k2 in exp_looked.keys():
			if not got_looked.has(k2):
				_fail("已探索层丢失: " + k2)
		print("  PASS: 已探索层 ", got_looked.keys())
		# 第二段：走真正的「继续游戏」流程
		main.continue_save(WORLD)
		if not await _wait_in_game(main):
			_fail("继续游戏 60s 内未就绪")
			_finish()
			return
		await process_frame
		_cmp_eq("续档层号", str(Game.level_id), str(exp.get("level", "")))
		_cmp_eq("续档血量", Game.hp, float(exp.get("hp", -2)), 0.5)
		_cmp_eq("续档理智", Game.sanity, float(exp.get("sanity", -2)), 0.5)
		var gpos: Vector3 = main.player.global_position
		var epos2: Array = exp.get("pos", [])
		if epos2.size() == 3:
			var dv2 := gpos.distance_to(Vector3(epos2[0], epos2[1], epos2[2]))
			if dv2 > 0.3:
				_fail("续档坐标偏差 %.3f (落点=%s)" % [dv2, gpos])
			else:
				print("  PASS: 续档坐标 (偏差 %.4f)" % dv2)
		if main.get("player") != null and int(main.player.inv_used()) == 0:
			_fail("续档后背包为空")
		_finish()
		return

	_fail("未知 mode: " + mode)
	_finish()

func _cmp_eq(label: String, a, b, tol := 0.01) -> void:
	if typeof(a) == TYPE_FLOAT and typeof(b) == TYPE_FLOAT:
		if absf(a - b) > tol:
			_fail("%s: 期望 %s 实得 %s" % [label, b, a])
		else:
			print("  PASS: ", label, " = ", a)
	else:
		if str(a) != str(b):
			_fail("%s: 期望 %s 实得 %s" % [label, b, a])
		else:
			print("  PASS: ", label, " = ", a)

func _finish() -> void:
	print("ACCEPT_FLOW_DONE mode=%s fails=%d" % [mode, fails.size()])
	quit(1 if fails.size() > 0 else 0)
