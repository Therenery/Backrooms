extends SceneTree
## 诊断：检查开局补给撒了多少、切出点形态分布。
## godot --headless --path . --script res://tools/diag_spawn.gd

var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var lv_db = root.get_node_or_null("Levels")
	for lid in ["L0", "L1", "L4"]:
		var def: Dictionary = lv_db.get_def(lid)
		var lv := Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		root.add_child(lv)
		lv.setup(def, 20240928)
		# 统计掉落物（不依赖 Pickups 全局类名，改看属性）
		var counts := {}
		var total := 0
		for c in lv.get_children():
			if c.get("item_id") != null:
				total += 1
				var id: String = str(c.item_id)
				counts[id] = counts.get(id, 0) + 1
		print("[", lid, "] 开局掉落物 ", total, " 个 -> ", counts)
		# 切出点形态
		var shapes := {}
		var tears := 0
		for c in lv.get_children():
			if c.get("_tears") != null:
				for t in c._tears:
					tears += 1
					var s: String = str(t.get_meta("shape", "?"))
					shapes[s] = shapes.get(s, 0) + 1
		print("[", lid, "] 当前切出点 ", tears, " 个 -> ", shapes)
		lv.free()
	print("注：切出点是按时间随机生成的，开局数量少是正常的；这里主要看形态是否多样。")
	quit(0)
	return true
