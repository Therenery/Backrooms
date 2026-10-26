extends SceneTree
## 平衡抽查（任务 6）：3 个层级的「进入—探索—拾取—切出」完整链路。
##   godot --headless --path . --script res://tools/probe_balance.gd
## 每层记录：载入耗时 / 场上拾取物 / 成功拾取 / 切出点等待 / 走进切出点是否切层。
## 退出码 0 = 三条链路全部走通。

const RUN_LEVELS := ["L0", "L1", "L10"]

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

func _wait(ms: int, cond: Callable) -> bool:
	var dl := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < dl:
		await process_frame
		if cond.call():
			return true
	return false

func _run() -> void:
	var Game = root.get_node("Game")
	var ps: PackedScene = load("res://scenes/main.tscn")
	main = ps.instantiate()
	root.add_child(main)
	if not await _wait(30000, func(): return main.get("menus") != null):
		_fail("主菜单未就绪")
		_finish()
		return
	main.start_singleplayer("normal", "survival", 20240928, "balance")
	if not await _wait(60000, func():
		return main.get("level") != null and main.get("player") != null \
			and is_instance_valid(main.level) and is_instance_valid(main.player)):
		_fail("进入游戏超时")
		_finish()
		return
	await create_timer(0.5).timeout

	var total_load := 0
	var total_pickups := 0
	var total_picked := 0
	for id in RUN_LEVELS:
		print("== 链路 %s ==" % id)
		var t0 := Time.get_ticks_msec()
		await main._load_level(id)
		var load_ms := Time.get_ticks_msec() - t0
		total_load += load_ms
		print("  进入: %d ms" % load_ms)
		await create_timer(3.0).timeout
		var lv = main.level
		var pl = main.player
		# ---- 探索与拾取：把场上所有拾取物按 E 等价方式收掉 ----
		var picks: Array = []
		for p in get_nodes_in_group("pickups"):
			if is_instance_valid(p) and p.get_parent() == lv:
				picks.append(p)
		var n0 := picks.size()
		total_pickups += n0
		print("  场上拾取物: %d" % n0)
		for p in picks:
			if not is_instance_valid(p):
				continue
			# 探索途中可能触发行进式切层（如 L10 沿路走 150m 到 L11）
			if str(Game.level_id) != id:
				break
			pl.global_position = p.global_position + Vector3(0, 0.4, 0)
			pl.velocity = Vector3.ZERO
			await create_timer(0.12).timeout
		if str(Game.level_id) != id:
			print("  探索途中行进式切层: %s -> %s（机制本身工作正常）" % [id, str(Game.level_id)])
			await create_timer(0.5).timeout
			continue
		await create_timer(0.8).timeout
		var remain := 0
		for p2 in get_nodes_in_group("pickups"):
			if is_instance_valid(p2) and p2.get_parent() == lv:
				remain += 1
		var picked := n0 - remain
		total_picked += picked
		print("  拾取成功: %d / %d" % [picked, n0])
		if picked == 0 and n0 > 0:
			_fail("%s: 场上有拾取物但一件也没收到" % id)
		# ---- 切出：等切出点出现，走进去 ----
		var t1 := Time.get_ticks_msec()
		var tear = null
		while Time.get_ticks_msec() - t1 < 90000:
			if str(Game.level_id) != id:
				break
			if is_instance_valid(lv):
				tear = lv.nearest_tear(pl.global_position)
				if tear != null and is_instance_valid(tear):
					break
			await create_timer(1.0).timeout
		if str(Game.level_id) != id:
			print("  等待切出点期间行进式切层: %s -> %s" % [id, str(Game.level_id)])
			await create_timer(0.5).timeout
			continue
		if tear == null or not is_instance_valid(tear):
			_fail("%s: 90 秒内没有出现切出点" % id)
			continue
		var tear_wait := (Time.get_ticks_msec() - t1) / 1000.0
		print("  切出点出现: 等待 %.1f s，距离 %.1f m" % [tear_wait,
			pl.global_position.distance_to(tear.global_position)])
		pl.global_position = tear.global_position
		pl.velocity = Vector3.ZERO
		var changed := await _wait(15000, func(): return str(Game.level_id) != id)
		if not changed:
			_fail("%s: 走进切出点后 15 秒未切层" % id)
			continue
		print("  切出成功: %s -> %s" % [id, str(Game.level_id)])
		await create_timer(0.5).timeout
	print("== 汇总 ==")
	print("  载入合计 %d ms；拾取物 %d，拾取成功 %d；失败 %d" % [
		total_load, total_pickups, total_picked, fails.size()])
	_finish()

func _finish() -> void:
	print("PROBE_BALANCE_DONE fails=%d" % fails.size())
	done = true
	quit(1 if fails.size() > 0 else 0)
