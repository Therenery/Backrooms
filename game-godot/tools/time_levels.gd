extends SceneTree

## 生成耗时探针：逐个层级 setup() 计时，找出加载最慢的层。
##   godot --headless --path . --script res://tools/time_levels.gd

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
	var rows: Array = []
	for id in ids:
		var def: Dictionary = lv_db.get_def(id)
		if def.is_empty():
			continue
		var lv := Node3D.new()
		lv.set_script(load("res://scripts/world/level.gd"))
		lv.prof = true
		print("=== LEVEL " + str(id) + " ===")
		var t0 := Time.get_ticks_usec()
		# 与 main.gd 一致：先 setup 再入树，这样 _ready() 里的拼贴块也算进来
		lv.setup(def, 20240928)
		root.add_child(lv)
		var t1 := Time.get_ticks_usec()
		var n := _count(lv)
		rows.append({"id": str(id), "ms": float(t1 - t0) / 1000.0, "nodes": n})
		lv.free()
	rows.sort_custom(func(a, b): return a["ms"] > b["ms"])
	print("---- level gen time ----")
	var total := 0.0
	for r in rows:
		total += r["ms"]
		print("%-8s %9.1f ms  nodes=%d" % [r["id"], r["ms"], r["nodes"]])
	print("TOTAL %.1f ms over %d levels" % [total, rows.size()])
	quit(0)
	return true

func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c
