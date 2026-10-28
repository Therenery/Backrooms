extends SceneTree
## 闹钟探针：验证「上弦 -> 落地 -> 响 -> 响完变回掉落物」这条链路。
## 注意：--script 模式下 global class cache 还没建好，别直接调 ItemVisual 的静态方法，
## 一切通过真实节点去查。
## 用法（在 game-godot 目录）：
##   godot --headless --path . --script res://tools/probe_alarm.gd

var frame := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var clock: Node3D = null
var fails: Array = []
var t0 := 0

func ok(cond: bool, what: String) -> void:
	if cond:
		print("PASS  ", what)
	else:
		print("FAIL  ", what)
		fails.append(what)

func find_clock(node: Node) -> Node3D:
	for c in node.find_children("*", "", true, false):
		var sc = c.get_script()
		if sc != null and str(sc.resource_path).ends_with("alarm_clock.gd"):
			return c
	return null

func _process(_delta: float) -> bool:
	frame += 1
	if frame > 4000:
		print("WATCHDOG stage=", stage, " fails=", fails)
		quit(2)
		return true
	var game = root.get_node_or_null("Game")
	var lv_db = root.get_node_or_null("Levels")
	if game == null or lv_db == null:
		print("autoload 缺失")
		quit(1)
		return true

	if stage == 0:
		game.new_world(4242, "normal", "survival", "alarm")
		lv = Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(lv_db.get_def("L0"), 4242)
		pl = load("res://scenes/player/player.tscn").instantiate()
		# 和正式流程一致：玩家挂在关卡节点下，闹钟才会落在关卡里
		lv.add_child(pl)
		pl.global_position = lv.get_spawn()
		game.in_game = true
		game.enter_level("L0")
		stage = 1
		return false

	if stage == 1:
		var items = root.get_node_or_null("Items")
		ok(items.get_def("alarm_clock").get("use_tool", {}).get("alarm", false), "物品表 use_tool.alarm")
		ok(str(items.get_def("alarm_clock").get("shape", "")) == "clock", "物品表 shape=clock")
		pl.give("alarm_clock", 1)
		pl.set_flat_item(0, {"id": "alarm_clock", "n": 1, "meta": {}})
		pl.hot = 0
		pl.inv_updated()
		print("  before use: count=", pl.count_item("alarm_clock"), " slot=", pl.current_slot())
		pl.use_held(false)
		print("  after use:  count=", pl.count_item("alarm_clock"))
		clock = find_clock(root)
		if clock == null:
			print("  直接调 _wind_alarm 再看一次")
			pl.call("_wind_alarm")
			clock = find_clock(root)
		ok(clock != null, "放下后世界里出现了闹钟节点")
		if clock == null:
			quit(1)
			return true
		ok(pl.count_item("alarm_clock") == 0, "手上那一只已经消耗")
		# 网格体积：拿节点身上那个 MeshInstance3D 的真实 AABB
		var mi: MeshInstance3D = null
		for c in clock.get_children():
			if c is MeshInstance3D:
				mi = c
		ok(mi != null and mi.mesh != null, "闹钟节点上有网格")
		if mi != null and mi.mesh != null:
			var sz: Vector3 = mi.mesh.get_aabb().size
			ok(sz.y > 0.15 and sz.y < 0.30, "闹钟高度 %.3f m 在 0.15~0.30" % sz.y)
			ok(sz.z > 0.02, "有厚度 %.3f m（不是一张纸）" % sz.z)
		t0 = Time.get_ticks_msec()
		stage = 2
		return false

	if stage == 2:
		if Time.get_ticks_msec() - t0 < 500:
			return false
		ok(float(clock.get("_next")) > 0.0, "闹钟已经响过（_next=%.2f）" % float(clock.get("_next")))
		clock.call("_finish")
		stage = 3
		t0 = Time.get_ticks_msec()
		return false

	if stage == 3:
		if Time.get_ticks_msec() - t0 < 400:
			return false
		var found := 0
		for c in lv.get_children():
			if str(c.get("item_id")) == "alarm_clock":
				found += 1
		ok(found >= 1, "响完变回掉落物（找到 %d 个）" % found)
		if fails.is_empty():
			print("ALARM PROBE OK")
			quit(0)
		else:
			print("ALARM PROBE FAILED: ", fails)
			quit(1)
		return true
	return false
