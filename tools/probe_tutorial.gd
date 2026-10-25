extends SceneTree
## 新手引导探针：真实启动 main 场景，走完三段式引导，捕捉脚本错误。
##   godot --headless --path . --script res://tools/probe_tutorial.gd
## 退出码 0 = 三段引导全部按预期推进。跑之前删掉 user://tutorial_seen.flag。

var started := false
var done := false
var fails: Array = []
var main: Node

func _process(_d: float) -> bool:
	if not started:
		started = true
		_run()
	return done

func _fail(m: String) -> void:
	fails.append(m)
	print("  FAIL: ", m)

func _wait(deadline_ms: int, cond: Callable) -> bool:
	var dl := Time.get_ticks_msec() + deadline_ms
	while Time.get_ticks_msec() < dl:
		await process_frame
		if cond.call():
			return true
	return false

func _run() -> void:
	# 干净起点
	var flag_path: String = "user://tutorial_seen.flag"
	if FileAccess.file_exists(flag_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(flag_path))
	var st = root.get_node("Settings")
	st.set_val("tutorial", true)
	st.set_val("language", "zh")

	var ps: PackedScene = load("res://scenes/main.tscn")
	main = ps.instantiate()
	root.add_child(main)
	if not await _wait(30000, func(): return main.get("menus") != null):
		_fail("主菜单未就绪")
		_finish()
		return

	main.start_singleplayer("normal", "survival", 424242, "tuto_probe")
	if not await _wait(60000, func():
		return main.get("level") != null and main.get("player") != null \
			and is_instance_valid(main.level) and is_instance_valid(main.player)):
		_fail("进入游戏超时")
		_finish()
		return
	await create_timer(0.5).timeout

	var tut = main.get("tutorial")
	if tut == null:
		_fail("tutorial 节点不存在")
		_finish()
		return
	if not tut.active or tut.stage != 0:
		_fail("引导未从第 1 段开始 (active=%s stage=%d)" % [str(tut.active), tut.stage])
		_finish()
		return
	print("PASS: 第 1 段开始（移动与环顾）")

	var pl = main.player
	# ---- 第 1 段：走 + 看 ----
	for i in range(60):
		pl.global_position += Vector3(0.2, 0, 0.1)
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(30, 20)
		Input.parse_input_event(ev)
		await process_frame
	if not await _wait(2000, func(): return tut.stage == 1):
		_fail("第 1 段未推进 (stage=%d walked=%.1f looked=%.0f)" % [tut.stage, tut._walked, tut._looked])
		_finish()
		return
	print("PASS: 第 1 段完成 -> 第 2 段（拾取与查看）")

	# ---- 第 2 段：拾取。先把视角压低看着地面，再在玩家面前 0.6m 撒一瓶杏仁水 ----
	var down := InputEventMouseMotion.new()
	down.relative = Vector2(0, 420)
	Input.parse_input_event(down)
	await process_frame
	var cam_fwd: Vector3 = pl.get_camera_forward()
	main.level.spawn_pickup("almond", 1, pl.global_position + cam_fwd * 0.6 + Vector3(0, 0.3, 0), {})
	if not await _wait(8000, func(): return tut._picked or tut.stage == 2):
		_fail("玩家未拾取到物品（背包总数未变）")
		_finish()
		return
	print("PASS: 已拾取，等待查看背包")
	# 打开背包看一眼再关上
	main.inventory_ui.open(false)
	await create_timer(0.4).timeout
	main.inventory_ui.close()
	if not await _wait(2000, func(): return tut.stage == 2):
		_fail("查看背包后第 2 段未完成 (stage=%d)" % tut.stage)
		_finish()
		return
	print("PASS: 第 2 段完成 -> 第 3 段（寻找切出点）")

	# ---- 第 3 段：靠近切出点给加强提示，再换层完成引导 ----
	# 切出点由 noclip_mgr 每 6~14 秒在玩家附近的暗处刷一个；
	# 等不到就换几个随机点位再等。
	var lvl = main.level
	var t = lvl.nearest_tear(pl.global_position)
	for attempt in range(10):
		if t != null:
			break
		var wp: Vector3 = lvl.walk_pts[randi() % lvl.walk_pts.size()]
		pl.global_position = wp + Vector3(0, 0.2, 0)
		pl.velocity = Vector3.ZERO
		await create_timer(3.0).timeout
		t = lvl.nearest_tear(pl.global_position)
	if t == null:
		_fail("L0 找不到切出点")
		_finish()
		return
	pl.global_position = t.global_position + Vector3(2, 0.2, 2)
	pl.velocity = Vector3.ZERO
	if not await _wait(3000, func(): return tut._near_hinted):
		_fail("靠近切出点后未给加强提示")
		_finish()
		return
	print("PASS: 切出点接近提示已出现")
	await main._load_level("L1")
	await create_timer(0.5).timeout
	if tut.active:
		_fail("换层后引导未结束")
		_finish()
		return
	if not FileAccess.file_exists(flag_path):
		_fail("完成后未写 tutorial_seen.flag")
		_finish()
		return
	print("PASS: 换层完成引导，标记已写")
	# ---- 复测：设置关掉引导时不再出现 ----
	if FileAccess.file_exists(flag_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(flag_path))
	st.set_val("tutorial", false)
	main.quit_to_menu(false)
	await create_timer(0.3).timeout
	main.start_singleplayer("normal", "survival", 424242, "tuto_probe2")
	if not await _wait(60000, func():
		return main.get("level") != null and main.get("player") != null \
			and is_instance_valid(main.level) and is_instance_valid(main.player)):
		_fail("二次进入游戏超时")
		_finish()
		return
	await create_timer(0.5).timeout
	if main.tutorial.active:
		_fail("设置关闭引导后仍然出现")
		_finish()
		return
	if not FileAccess.file_exists(flag_path):
		_fail("设置关闭时未写 seen 标记（下次还会弹）")
		_finish()
		return
	print("PASS: 设置关闭引导后不再出现")
	_finish()

func _finish() -> void:
	print("PROBE_TUTORIAL_DONE fails=%d" % fails.size())
	done = true
	quit(1 if fails.size() > 0 else 0)
