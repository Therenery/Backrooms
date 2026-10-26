extends SceneTree
## 交互密度探针：真实建起 5×5 活动窗口，逐块统计可交互节点数量。
##
## 用法：
##   godot --headless --path . --script res://tools/probe_interact_count.gd --level L0
## 可选用户参数：
##   -- --level L0 --radius 2 --seed 20261026
##
## 交互节点判定：实现了 ilabel() 或 interact() 的节点。拾取物也算。
## 另外打印 L1（非分块层）的等效密度，作为“每块应该有多少互动”的参照。

## level.gd 里引用了 Net/Game 等 autoload。--script 模式下 autoload 的全局名
## 在解析阶段还没注册，preload 会在编译期直接报 "Identifier not found"，
## 所以和 smoke_levels 一样，等运行时再 load。
const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")

var done := false

func _process(_delta: float) -> bool:
	if done:
		return true
	done = true
	var uargs := OS.get_cmdline_user_args()
	var level_id := _arg(uargs, "--level", "L0")
	var radius := int(_arg(uargs, "--radius", "2"))
	var seed := int(_arg(uargs, "--seed", "20261026"))

	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		print("autoload Levels missing")
		quit(1)
		return true
	var def: Dictionary = lv_db.get_def(level_id)
	if def.is_empty():
		print("missing level: ", level_id)
		quit(1)
		return true

	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	# 必须先 setup 再入树：分块层的 chunk_mgr 在 _ready() 里按 def 创建，
	# 反过来会拿到一个没有几何的空层。
	lv.setup(def, seed)
	root.add_child(lv)

	if lv.chunk_mgr != null:
		lv.chunk_mgr.prewarm(Vector2i(0, 0), radius)
		_report_chunked(lv, level_id, seed, radius)
	else:
		_report_whole(lv, level_id, seed, float(def.get("cell", 4.0)))
	lv.free()

	if level_id == "L0":
		_report_l1_reference(seed)
		print("PROBE interact PASS")
		quit(0)
	else:
		print("PROBE interact OK")
		quit(0)
	return true

func _arg(args: PackedStringArray, key: String, fallback: String) -> String:
	var i := args.find(key)
	if i >= 0 and i + 1 < args.size():
		return str(args[i + 1])
	return fallback

func _report_chunked(lv, level_id: String, seed: int, radius: int) -> void:
	var keys: Array = lv.chunk_mgr.active.keys()
	keys.sort_custom(func(a, b):
		if a.x != b.x:
			return a.x < b.x
		return a.y < b.y)
	var total := 0
	var total_nodes := 0
	var chunk_n := 0
	var pickups := 0
	var props := 0
	var craft := 0
	print("[interact] level=%s seed=%d window=%dx%d chunks=%d" %
		[level_id, seed, radius * 2 + 1, radius * 2 + 1, keys.size()])
	for c in keys:
		var info: Dictionary = lv.chunk_mgr.active[c]
		var holder: Node3D = info["node"]
		var r := _count_tree(holder, {"nodes": 0, "interact": 0, "pickup": 0, "props": 0, "craft": 0})
		total += int(r["interact"])
		total_nodes += int(r["nodes"])
		pickups += int(r["pickup"])
		props += int(r["props"])
		craft += int(r["craft"])
		chunk_n += 1
		print("  chunk(%d,%d) interact=%d nodes=%d [prop=%d pickup=%d craft=%d]" %
			[c.x, c.y, int(r["interact"]), int(r["nodes"]),
				int(r["props"]), int(r["pickup"]), int(r["craft"])])
	var avg := float(total) / float(maxi(chunk_n, 1))
	print("[interact] total=%d avg_per_chunk=%.2f prop=%d pickup=%d craft=%d avg_nodes=%.1f" %
		[total, avg, props, pickups, craft, float(total_nodes) / float(maxi(chunk_n, 1))])

## 非分块层（L1）：统计整层，再按面积折算成“一个 L0 块”的等效密度。
func _report_whole(lv, level_id: String, seed: int, cell: float) -> void:
	var r := _count_tree(lv, {"nodes": 0, "interact": 0, "pickup": 0, "props": 0, "craft": 0})
	var w := float(lv.W) * cell
	var h := float(lv.H) * cell
	var area := w * h
	# 参照面积固定用 L0 的一块（8 格 × 4.2m），不能拿别的层的 cell 来算，
	# 否则会把 L1 的 8m 格当成 L0 的 4.2m 格，密度虚高 3.6 倍。
	var l0_area := float(Grid.CHUNK_CELLS * Grid.CHUNK_CELLS) * 4.2 * 4.2
	print("[interact] level=%s seed=%d whole size=%.0fx%.0fm area=%.0fm2 interact=%d prop=%d pickup=%d craft=%d" %
		[level_id, seed, w, h, area, int(r["interact"]), int(r["props"]),
			int(r["pickup"]), int(r["craft"])])
	print("[interact] per_l0_chunk_equiv=%.2f (l0_chunk_area=%.0fm2)" %
		[float(r["interact"]) * l0_area / maxf(area, 1.0), l0_area])

func _report_l1_reference(seed: int) -> void:
	var lv_db = root.get_node_or_null("Levels")
	var def: Dictionary = lv_db.get_def("L1")
	if def.is_empty():
		return
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/world/level.gd"))
	# 必须先 setup 再入树：分块层的 chunk_mgr 在 _ready() 里按 def 创建，
	# 反过来会拿到一个没有几何的空层。
	lv.setup(def, seed)
	root.add_child(lv)
	_report_whole(lv, "L1(ref)", seed, float(def.get("cell", 8.0)))
	lv.free()

func _count_tree(n: Node, acc: Dictionary) -> Dictionary:
	acc["nodes"] = int(acc["nodes"]) + 1
	var is_pickup := n.has_method("_collect")
	var is_interact := n.has_method("ilabel") or n.has_method("interact")
	if is_interact:
		acc["interact"] = int(acc["interact"]) + 1
		if is_pickup:
			acc["pickup"] = int(acc["pickup"]) + 1
		elif str(n.get("label_key")) == "interact_craft":
			acc["craft"] = int(acc["craft"]) + 1
		else:
			acc["props"] = int(acc["props"]) + 1
	for c in n.get_children():
		_count_tree(c, acc)
	return acc
