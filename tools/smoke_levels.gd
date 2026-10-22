extends SceneTree
## 开发用冒烟测试：按不同种子真实生成每一个层级的几何/道具/实体，
## 报出运行期脚本错误。用法（在 game-godot 目录）：
##   godot --headless --path . --script res://tools/smoke_levels.gd
## 退出码 0 = 没报错。

var errors := 0
var done := false

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("autoload Levels missing")
		quit(1)
		return true
	var ids: Array = lv_db.all_ids(true, true)
	print("---- level smoke ----")
	print("levels: ", ids.size())
	var seeds := [1, 7777, 424242]
	for sid in seeds:
		for id in ids:
			var def: Dictionary = lv_db.get_def(id)
			if def.is_empty():
				print("  MISSING DEF: ", id)
				errors += 1
				continue
			var lv := Node3D.new()
			lv.set_script(load("res://scripts/world/level.gd"))
			root.add_child(lv)
			lv.setup(def, int(sid))
			var spawn: Vector3 = lv.get_spawn()
			if spawn == Vector3.INF or is_nan(spawn.x):
				print("  BAD SPAWN: ", id, " seed ", sid)
				errors += 1
			lv.free()
	print("errors: ", errors)
	print("SMOKE OK" if errors == 0 else "SMOKE FAILED")
	quit(1 if errors > 0 else 0)
	return true
