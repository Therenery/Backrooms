extends SceneTree
## 实测 L0 到底会不会生成切出点（tear）。玩家反馈"看不见切出点"。
##   godot --headless --path . --script res://tools/diag_tears_l0.gd
##
## 启动方式照抄 smoke_play；跑 60 秒，每次 tick_spawn 都报结果。

var frame := 0
var stage := 0
var lv: Node3D
var pl: CharacterBody3D
var _mgr = null

func _process(_delta: float) -> bool:
	frame += 1
	var game = root.get_node_or_null("Game")
	var lv_db = root.get_node_or_null("Levels")
	if game == null or lv_db == null:
		quit(1); return true

	if stage == 0:
		game.new_world(12345, "normal", "survival", "diag")
		var def: Dictionary = lv_db.get_def("L0")
		lv = Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 12345)
		pl = load("res://scenes/player/player.tscn").instantiate()
		root.add_child(pl)
		pl.global_position = lv.get_spawn()
		game.in_game = true
		game.enter_level("L0")
		print("== L0 切出点实测 ==")
		print("  tear_max=", def.get("tear_max"), " tear_wall_only=", def.get("tear_wall_only"),
			" tear_dark_bias=", def.get("tear_dark_bias"),
			" tear_disabled=", def.get("tear_disabled", false))
		print("  infinite=", def.get("infinite", false))
		print("  level meta walk_points=", (lv.get_meta("walk_points", []) as Array).size(),
			" light_points=", (lv.get_meta("light_points", []) as Array).size())
		# 找 noclip 管理器
		for c in lv.get_children():
			if c.get("_tears") != null:
				_mgr = c
				break
		if _mgr == null:
			# 可能挂在别处
			var stack: Array = [lv]
			while not stack.is_empty():
				var cur: Node = stack.pop_back()
				if cur.get("_tears") != null:
					_mgr = cur
					break
				for cc in cur.get_children():
					stack.append(cc)
		print("  noclip 管理器: ", ("找到 " + str(_mgr)) if _mgr != null else "【没找到】")
		if _mgr != null:
			print("    tear_disabled()=", _mgr.call("tear_disabled"),
				" max_tears()=", _mgr.call("max_tears"))
		stage = 1
		return false

	if stage == 1:
		# 每 5 秒手动催一次 tick_spawn，并报活跃数
		if frame % 300 == 0:
			var sec := float(frame) / 60.0
			if _mgr != null:
				var before: int = _mgr.call("active_count")
				_mgr.call("tick_spawn")
				var after: int = _mgr.call("active_count")
				print("  t=%5.1f  手动 tick_spawn: %d -> %d" % [sec, before, after])
			else:
				print("  t=%5.1f  【没有 noclip 管理器】" % sec)
		if frame >= 60 * 60:
			stage = 2
		return false

	if stage == 2:
		if _mgr != null:
			print("  最终活跃切出点: ", _mgr.call("active_count"))
			# 直接问一次"找暗点"为什么失败
			var spot: Dictionary = _mgr.call("_find_dark_spot", pl.global_position)
			print("  _find_dark_spot 结果 pos=", spot.get("pos", "?"),
				" surface=", spot.get("surface", "?"))
		print("  ==== 结束 ====")
		quit(0)
		return true
	return false
