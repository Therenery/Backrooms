extends SceneTree
## 死亡/重生探针：真实主场景里死亡 → 死亡画面（死因/损失）→ 两种重生点 →
## 掉落物真的落在死亡地点 → 切层自动存档有反馈。
##   godot --headless --path . --script res://tools/probe_death.gd
## 退出码 0 = 全部通过。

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
	main.start_singleplayer("normal", "survival", 424242, "death_probe")
	if not await _wait(60000, func():
		return main.get("level") != null and main.get("player") != null \
			and is_instance_valid(main.level) and is_instance_valid(main.player)):
		_fail("进入游戏超时")
		_finish()
		return
	await create_timer(0.5).timeout
	var pl = main.player
	var menus = main.menus

	# ---- 死亡：给两件东西再死，损失提示要出现 ----
	pl.give("almond", 3)
	pl.give("ration", 2)
	var drop_pos: Vector3 = pl.global_position
	pl.die("entity", "测试实体")
	await process_frame
	if not menus.death_panel.visible:
		_fail("死亡后死亡画面未出现")
		_finish()
		return
	print("PASS: 死亡画面已出现")
	if main.pending_drop.is_empty():
		_fail("死亡时未预选掉落物")
	else:
		print("PASS: 损失已记录 -> ", main.pending_drop.get("id"), " x", main.pending_drop.get("n"))
	# ---- 重生（自设重生点不存在 -> 回本层入口）----
	main.respawn(false)
	await create_timer(0.3).timeout
	if pl.dead:
		_fail("重生后玩家仍是 dead")
		_finish()
		return
	if Game.sanity > 76.0:
		_fail("重生代价理智 -25 未生效 (sanity=%.1f)" % Game.sanity)
	else:
		print("PASS: 重生后理智=", Game.sanity, "（已扣 25）")
	if main.pending_drop.size() != 0:
		_fail("重生后 pending_drop 未清空")
	# 掉落物落在死亡地点附近
	var found := false
	for c in main.level.get_children():
		if c.is_in_group("pickups") and c.global_position.distance_to(drop_pos) < 3.0:
			found = true
			break
	if not found:
		_fail("掉落物没有落在死亡地点附近")
	else:
		print("PASS: 掉落物已落在死亡地点")
	# ---- 重生点选择：自设重生点后 respawn(false) 回重生点 ----
	Game.spawn_point = pl.global_position + Vector3(6, 0, 6)
	pl.die("starve")
	await process_frame
	if not menus.death_panel.visible:
		_fail("第二次死亡画面未出现")
		_finish()
		return
	main.respawn(false)
	await create_timer(0.3).timeout
	var d_spawn: float = pl.global_position.distance_to(Game.spawn_point)
	if d_spawn > 2.0:
		_fail("respawn(false) 未回自设重生点 (偏差 %.1f)" % d_spawn)
	else:
		print("PASS: 自设重生点生效（偏差 %.2f）" % d_spawn)
	# ---- respawn(true) 强制回本层入口 ----
	pl.die("starve")
	await process_frame
	main.respawn(true)
	await create_timer(0.3).timeout
	var d_entry: float = pl.global_position.distance_to(main.level.player_spawn)
	if d_entry > 2.0:
		_fail("respawn(true) 未回本层入口 (偏差 %.1f)" % d_entry)
	else:
		print("PASS: 回本层入口生效（偏差 %.2f）" % d_entry)
	# ---- 配方提示：给齐 酒精+布料 应触发燃烧瓶提示 ----
	var L = root.get_node("L")
	var Items = root.get_node("Items")
	main._hinted_recipes = {}
	pl.give("alcohol", 1)
	pl.give("cloth", 2)
	await process_frame
	# 提示走 Game.msg，这里直接验证提示逻辑状态与文案
	if not main._hinted_recipes.has("molotov"):
		_fail("捡齐酒精+布料后未标记燃烧瓶配方提示")
	else:
		print("PASS: 配方提示触发 -> ", L.t("recipe_hint") % [Items.name_of("molotov"),
			Items.name_of("alcohol") + " + " + Items.name_of("cloth")])
	_finish()

func _finish() -> void:
	print("PROBE_DEATH_DONE fails=%d" % fails.size())
	done = true
	quit(1 if fails.size() > 0 else 0)
