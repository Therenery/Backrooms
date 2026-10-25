extends SceneTree
## 临时：只生成一层，看它是不是自己会崩。用完即删。
## godot --headless --path . --script res://tools/_t_spawn.gd -- --id=L4

var _done := false
var _id := "L4"

func _process(_d: float) -> bool:
	if _done:
		return true
	_done = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--id="):
			_id = a.substr(5)
	var db = root.get_node_or_null("Levels")
	var def: Dictionary = db.get_def(_id).duplicate(true)
	def["tile_r"] = 0
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	print("setup 开始")
	lv.setup(def, 20240928)
	print("setup 完成，准备进树")
	root.add_child(lv)
	print("进树完成")
	lv.free()
	print("OK")
	quit(0)
	return true
