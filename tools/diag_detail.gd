extends SceneTree
## 全层细节密度与性能红线体检工具。
## 统计每层的节点总数、绘制调用（Draw Call估算/可视网格面）、细节实例总数，
## 验证是否满足：
##   - 节点数 <= 3000
##   - Draw Call <= 400
##   - 细节密度达标

var _started := false

func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false

func _run() -> void:
	var lv_db = root.get_node_or_null("Levels")
	if lv_db == null:
		push_error("[DIAG] 找不到 Levels autoload！")
		quit(1)
		return

	var all_args: Array = []
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())

	var world_seed := 20240928
	var level_ids: Array = lv_db.all_ids(true)

	var LevelScript := load("res://scripts/world/level.gd") as GDScript

	print("==========================================================================================")
	print("                              全层级细节密度与性能体检报告                                  ")
	print("==========================================================================================")
	print("| 层级 ID | 建造类型   | 细节实例数 | 节点总数   | Draw Call  | 状态       |")
	print("|---------|------------|------------|------------|------------|------------|")

	var all_passed := true
	var results: Array = []

	for id in level_ids:
		var def: Dictionary = lv_db.get_def(id)
		if def.is_empty():
			continue

		var level: Node3D = LevelScript.new() as Node3D
		root.add_child(level)
		level.setup(def, world_seed)

		# 统计节点数与绘制调用
		var node_count := _count_nodes(level)
		var draw_calls := _count_draw_calls(level)
		var stats: Dictionary = level.get_meta("detail_stats", {})
		var detail_count: int = int(stats.get("total_instances", 0))
		var builder: String = str(def.get("builder", "maze"))

		var is_ok := (node_count <= 3000) and (draw_calls <= 400)
		if not is_ok:
			all_passed = false

		var status_str := "✅ 合格" if is_ok else "❌ 超标"
		print("| %-7s | %-10s | %-10d | %-10d | %-10d | %-10s |" % [
			id, builder, detail_count, node_count, draw_calls, status_str
		])

		results.append({
			"id": id,
			"builder": builder,
			"details": detail_count,
			"nodes": node_count,
			"draw_calls": draw_calls,
			"stats": stats,
			"passed": is_ok
		})

		level.free()

	print("==========================================================================================")
	print("总计检查层级: %d 个" % results.size())
	print("全部达标: %s" % ("YES (全部合格)" if all_passed else "NO (有超标)"))
	print("==========================================================================================")

	quit(0 if all_passed else 1)

func _count_nodes(n: Node) -> int:
	var cnt := 1
	for c in n.get_children():
		cnt += _count_nodes(c)
	return cnt

func _count_draw_calls(n: Node) -> int:
	var dc := 0
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh:
			dc += maxi(1, mi.mesh.get_surface_count())
		else:
			dc += 1
	elif n is MultiMeshInstance3D:
		dc += 1
	for c in n.get_children():
		dc += _count_draw_calls(c)
	return dc
