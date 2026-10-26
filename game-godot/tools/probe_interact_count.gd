extends SceneTree
## 交互盘点：逐层统计可交互物与拾取物数量，按脚本归类。
## godot --headless --path . --script res://tools/probe_interact_count.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("NO_LEVELS_AUTOLOAD")
		quit(1)
		return true
	for id in ["L0", "L1", "L5", "L10", "L11"]:
		var def: Dictionary = lv_db.get_def(id)
		var lv := Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 20240928)
		var counts := {}
		var pickups := 0
		var total := 0
		var stack: Array = [lv]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			total += 1
			if n.has_method("interact") or n.has_method("interact_target"):
				var key := "?"
				var s = n.get_script()
				if s != null:
					key = str(s.resource_path).get_file()
				counts[key] = counts.get(key, 0) + 1
			if n.has_method("pickup") or n.is_in_group("pickup"):
				pickups += 1
			for c in n.get_children():
				stack.append(c)
		print("LEVEL ", id, " nodes=", total, " pickups=", pickups)
		for k in counts.keys():
			print("    ", k, " x", counts[k])
		lv.free()
	quit(0)
	return true
