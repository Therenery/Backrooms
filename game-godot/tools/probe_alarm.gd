extends SceneTree
## 闹钟探针：验证「上弦 -> 落地 -> 响 -> 中途右键收起 / 响完变回掉落物」，
## 以及电池闹钟「没电池不给放、有电池扣一节」这两条。
## 注意：--script 模式下 global class cache 还没建好，别直接调 ItemVisual 的静态方法。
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

func hold(id: String) -> void:
	pl.set_flat_item(0, {"id": id, "n": 1, "meta": {}})
	pl.hot = 0
	pl.inv_updated()

func _process(_delta: float) -> bool:
	frame += 1
	if frame > 6000:
		print("WATCHDOG stage=", stage, " fails=", fails)
		quit(2)
		return true
	var game = root.get_node_or_null("Game")
	var lv_db = root.get_node_or_null("Levels")
	var items = root.get_node_or_null("Items")
	if game == null or lv_db == null or items == null:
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
		ok(items.get_def("alarm_clock").get("use_tool", {}).get("alarm", false), "发条闹钟 use_tool.alarm")
		ok(not items.get_def("alarm_clock").get("use_tool", {}).get("needs_battery", false), "发条闹钟不吃电池")
		ok(items.get_def("alarm_clock_battery").get("use_tool", {}).get("needs_battery", false), "电池闹钟 needs_battery")
		ok(not items.get_def("battery_aa").is_empty(), "五号电池在物品表里")
		ok(str(items.get_def("alarm_clock").get("shape", "")) == "clock", "闹钟 shape=clock")
		# ---- 发条闹钟：放下 ----
		pl.give("alarm_clock", 1)
		hold("alarm_clock")
		pl.use_held(false)
		clock = find_clock(lv)
		ok(clock != null, "发条闹钟落到地上")
		ok(pl.count_item("alarm_clock") == 0, "手上那只已经消耗")
		var mi: MeshInstance3D = null
		for c in clock.get_children():
			if c is MeshInstance3D:
				mi = c
		ok(mi != null and mi.mesh != null, "闹钟节点上有网格")
		if mi != null and mi.mesh != null:
			var sz: Vector3 = mi.mesh.get_aabb().size
			ok(sz.y > 0.15 and sz.y < 0.30, "闹钟高度 %.3f m" % sz.y)
		ok(clock.is_in_group("pickups"), "响着的闹钟在 pickups 组里（右键才认它）")
		ok(clock.has_method("ilabel") and clock.ilabel(pl) != "", "有交互提示文案")
		t0 = Time.get_ticks_msec()
		stage = 2
		return false

	if stage == 2:
		if Time.get_ticks_msec() - t0 < 500:
			return false
		ok(float(clock.get("_next")) > 0.0, "响过了（_next=%.2f）" % float(clock.get("_next")))
		# ---- 响的中途收起来 ----
		clock.interact(pl)
		stage = 3
		t0 = Time.get_ticks_msec()
		return false

	if stage == 3:
		if Time.get_ticks_msec() - t0 < 300:
			return false
		ok(not is_instance_valid(clock), "收起后闹钟节点消失")
		ok(pl.count_item("alarm_clock") == 1, "闹钟回到包里")
		# ---- 电池闹钟：没电池 ----
		hold("alarm_clock_battery")
		var nb: int = pl.count_item("alarm_clock_battery")
		pl.use_held(false)
		ok(find_clock(lv) == null, "没电池时放不下去")
		ok(pl.count_item("alarm_clock_battery") == nb, "没电池时闹钟还在手上（%d）" % nb)
		# ---- 电池闹钟：有电池 ----
		pl.give("battery_aa", 2)
		pl.use_held(false)
		clock = find_clock(lv)
		ok(clock != null, "装了电池就放得下去")
		ok(str(clock.get("item_id")) == "alarm_clock_battery", "落下的是电池闹钟")
		ok(pl.count_item("battery_aa") == 1, "扣掉一节电池（剩 %d）" % pl.count_item("battery_aa"))
		ok(pl.count_item("alarm_clock_battery") == nb - 1, "电池闹钟从手上消耗")
		clock.call("_finish")
		stage = 4
		t0 = Time.get_ticks_msec()
		return false

	if stage == 4:
		if Time.get_ticks_msec() - t0 < 400:
			return false
		var found := 0
		for c in lv.get_children():
			if str(c.get("item_id")) == "alarm_clock_battery":
				found += 1
		ok(found >= 1, "响完变回电池闹钟掉落物（%d 个）" % found)
		if fails.is_empty():
			print("ALARM PROBE OK")
			quit(0)
		else:
			print("ALARM PROBE FAILED: ", fails)
			quit(1)
		return true
	return false
